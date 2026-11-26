locals {
  ecs_trust_policy = jsonencode({
    Version = "2012-10-17"
    Statement = [{
      Effect    = "Allow"
      Action    = "sts:AssumeRole"
      Principal = { Service = "ecs-tasks.amazonaws.com" }
      Condition = {
        StringEquals = { "aws:SourceAccount" = data.aws_caller_identity.current.account_id }
        ArnLike      = { "aws:SourceArn" = "arn:${data.aws_partition.current.partition}:ecs:${data.aws_region.current.region}:${data.aws_caller_identity.current.account_id}:*" }
      }
    }]
  })

  parameter_arns = distinct([for item in var.secrets : item.valueFrom if try(split(":", item.valueFrom)[2], "") == "ssm"])
  # Secret JSON-key/version selectors are not part of the IAM secret resource ARN.
  secret_arns = distinct([for item in var.secrets : try(join(":", slice(split(":", item.valueFrom), 0, 7)), item.valueFrom) if try(split(":", item.valueFrom)[2], "") == "secretsmanager"])
}

resource "aws_iam_role" "execution" {
  name_prefix        = "${var.name}-execution-"
  assume_role_policy = local.ecs_trust_policy
  tags               = var.tags
}

resource "aws_iam_role_policy" "execution" {
  name = "image-logs-and-injection"
  role = aws_iam_role.execution.id
  policy = jsonencode({
    Version = "2012-10-17"
    Statement = concat([
      { Effect = "Allow", Action = ["ecr:GetAuthorizationToken"], Resource = "*" },
      { Effect = "Allow", Action = ["ecr:BatchCheckLayerAvailability", "ecr:GetDownloadUrlForLayer", "ecr:BatchGetImage"], Resource = aws_ecr_repository.this.arn },
      { Effect = "Allow", Action = ["logs:CreateLogStream", "logs:PutLogEvents"], Resource = "${aws_cloudwatch_log_group.this.arn}:*" }
      ],
      length(local.parameter_arns) > 0 ? [{ Effect = "Allow", Action = ["ssm:GetParameters"], Resource = local.parameter_arns }] : [],
      length(local.secret_arns) > 0 ? [{ Effect = "Allow", Action = ["secretsmanager:GetSecretValue"], Resource = local.secret_arns }] : [],
      length(var.kms_key_arns) > 0 ? [{ Effect = "Allow", Action = ["kms:Decrypt"], Resource = sort(tolist(var.kms_key_arns)) }] : []
    )
  })
}

resource "aws_iam_role" "task" {
  name_prefix        = "${var.name}-task-"
  assume_role_policy = local.ecs_trust_policy
  tags               = var.tags
}

resource "aws_iam_role_policy" "task" {
  count  = var.task_role_policy_json == null ? 0 : 1
  name   = "application"
  role   = aws_iam_role.task.id
  policy = var.task_role_policy_json
}

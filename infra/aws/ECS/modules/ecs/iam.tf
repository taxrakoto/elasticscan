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

resource "aws_iam_policy" "execution" {
  name_prefix = "${var.name}-execution-"
  description = "Repository image reads and selected API configuration injection"
  # Intentionally untagged for playground identities without iam:TagPolicy.
  policy = jsonencode({
    Version = "2012-10-17"
    Statement = concat([
      { Effect = "Allow", Action = ["ecr:GetAuthorizationToken"], Resource = "*" },
      { Effect = "Allow", Action = ["ecr:BatchCheckLayerAvailability", "ecr:GetDownloadUrlForLayer", "ecr:BatchGetImage"], Resource = aws_ecr_repository.this.arn }
      ],
      var.enable_cloudwatch_logs ? [{ Effect = "Allow", Action = ["logs:CreateLogStream", "logs:PutLogEvents"], Resource = "${aws_cloudwatch_log_group.this[0].arn}:*" }] : [],
      length(local.parameter_arns) > 0 ? [{ Effect = "Allow", Action = ["ssm:GetParameters"], Resource = local.parameter_arns }] : [],
      length(local.secret_arns) > 0 ? [{ Effect = "Allow", Action = ["secretsmanager:GetSecretValue"], Resource = local.secret_arns }] : [],
      length(var.kms_key_arns) > 0 ? [{ Effect = "Allow", Action = ["kms:Decrypt"], Resource = sort(tolist(var.kms_key_arns)) }] : []
    )
  })
}

resource "aws_iam_role_policy_attachment" "execution" {
  role       = aws_iam_role.execution.name
  policy_arn = aws_iam_policy.execution.arn
}

resource "aws_iam_role" "task" {
  name_prefix        = "${var.name}-task-"
  assume_role_policy = local.ecs_trust_policy
  tags               = var.tags
}

resource "aws_iam_policy" "task" {
  count       = var.task_role_policy_json == null ? 0 : 1
  name_prefix = "${var.name}-application-"
  description = "Application-specific AWS permissions"
  policy      = var.task_role_policy_json
  # Intentionally untagged for playground identities without iam:TagPolicy.
}

resource "aws_iam_role_policy_attachment" "task" {
  count      = var.task_role_policy_json == null ? 0 : 1
  role       = aws_iam_role.task.name
  policy_arn = aws_iam_policy.task[0].arn
}

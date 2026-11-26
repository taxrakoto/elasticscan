mock_provider "aws" {
  mock_data "aws_region" {
    defaults = { region = "us-east-1" }
  }
  mock_data "aws_partition" {
    defaults = { partition = "aws" }
  }
  mock_data "aws_caller_identity" {
    defaults = { account_id = "123456789012" }
  }
  mock_data "aws_lb_target_group" {
    defaults = { target_type = "instance", port = 8000 }
  }
  mock_resource "aws_ecr_repository" {
    defaults = {
      repository_url = "123456789012.dkr.ecr.us-east-1.amazonaws.com/test-api"
      arn            = "arn:aws:ecr:us-east-1:123456789012:repository/test-api"
    }
  }
  mock_resource "aws_iam_policy" {
    defaults = { arn = "arn:aws:iam::123456789012:policy/test-policy" }
  }
  mock_resource "aws_iam_role" {
    defaults = { arn = "arn:aws:iam::123456789012:role/test-role" }
  }
  mock_resource "aws_ecs_task_definition" {
    defaults = { arn = "arn:aws:ecs:us-east-1:123456789012:task-definition/test-api:1" }
  }
  mock_resource "aws_ecs_cluster" {
    defaults = {
      id  = "arn:aws:ecs:us-east-1:123456789012:cluster/fastapi-cluster"
      arn = "arn:aws:ecs:us-east-1:123456789012:cluster/fastapi-cluster"
    }
  }
}

variables {
  name                  = "test-api"
  cluster_name          = "fastapi-cluster"
  autoscaling_group_arn = "arn:aws:autoscaling:us-east-1:123456789012:autoScalingGroup:11111111-1111-1111-1111-111111111111:autoScalingGroupName/test"
  target_group_arn      = "arn:aws:elasticloadbalancing:us-east-1:123456789012:targetgroup/test/1234567890123456"
  tags                  = { Project = "test-api" }
}

run "bootstrap_and_secure_injection" {
  command = apply
  variables {
    secrets = [{ name = "PGPASSWORD", valueFrom = "arn:aws:secretsmanager:us-east-1:123456789012:secret:db-AbCdEf:password::" }]
  }
  assert {
    condition     = length(coalesce(aws_iam_policy.execution.tags, {})) == 0
    error_message = "Execution policies must not request iam:TagPolicy even when other ECS resources have tags."
  }
  assert {
    condition     = aws_ecs_service.this.desired_count == 0 && length(aws_ecs_service.this.load_balancer) == 0
    error_message = "Bootstrap must not pull missing images or introduce a second target registration owner."
  }
  assert {
    condition     = contains(flatten([for stmt in jsondecode(aws_iam_policy.execution.policy).Statement : stmt.Resource]), "arn:aws:secretsmanager:us-east-1:123456789012:secret:db-AbCdEf")
    error_message = "Secret JSON selectors must be stripped from IAM resource ARNs."
  }
  assert {
    condition     = jsondecode(aws_ecs_task_definition.this.container_definitions)[0].portMappings[0].hostPort == 8000 && aws_ecs_task_definition.this.network_mode == "bridge"
    error_message = "ASG target routing requires the configured fixed host port."
  }
}

run "local_logs_without_cloudwatch_permissions" {
  command = apply
  variables {
    enable_cloudwatch_logs    = false
    enable_container_insights = false
  }
  assert {
    condition     = length(aws_cloudwatch_log_group.this) == 0 && output.log_group_name == null
    error_message = "Disabling CloudWatch must omit the log group and its retention policy."
  }
  assert {
    condition     = jsondecode(aws_ecs_task_definition.this.container_definitions)[0].logConfiguration.logDriver == "json-file"
    error_message = "Without CloudWatch, container logs must use local Docker logging."
  }
  assert {
    condition     = !strcontains(aws_iam_policy.execution.policy, "logs:")
    error_message = "The execution role must not require CloudWatch Logs permissions when logging is disabled."
  }
  assert {
    condition     = one(aws_ecs_cluster.this.setting).value == "disabled"
    error_message = "Container Insights must be disabled when explicitly requested."
  }
}

run "optional_application_managed_policy" {
  command = apply
  variables {
    task_role_policy_json = jsonencode({
      Version = "2012-10-17"
      Statement = [{
        Effect   = "Allow"
        Action   = ["sns:Publish"]
        Resource = "arn:aws:sns:us-east-1:123456789012:test-topic"
      }]
    })
  }
  assert {
    condition     = length(coalesce(aws_iam_policy.task[0].tags, {})) == 0
    error_message = "Optional application policies must remain untagged for the playground."
  }
}

run "reject_ip_target_group" {
  command = plan
  override_data {
    target = data.aws_lb_target_group.existing
    values = { target_type = "ip", port = 8000 }
  }
  expect_failures = [aws_ecs_task_definition.this]
}

run "reject_target_port_mismatch" {
  command = plan
  override_data {
    target = data.aws_lb_target_group.existing
    values = { target_type = "instance", port = 9000 }
  }
  expect_failures = [aws_ecs_task_definition.this]
}

run "reject_duplicate_environment_names" {
  command = plan
  variables {
    environment = { API_KEY = "not-a-real-key" }
    secrets     = [{ name = "API_KEY", valueFrom = "arn:aws:ssm:us-east-1:123456789012:parameter/test/api-key" }]
  }
  expect_failures = [var.secrets]
}

run "reject_mutable_latest_tag" {
  command = plan
  variables { image_tag = "latest" }
  expect_failures = [var.image_tag]
}

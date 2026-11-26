mock_provider "aws" {
  mock_data "aws_availability_zones" {
    defaults = { names = ["us-east-1a", "us-east-1b"] }
  }
  mock_data "aws_partition" {
    defaults = { partition = "aws" }
  }
  mock_data "aws_region" {
    defaults = { region = "us-east-1" }
  }
  mock_data "aws_caller_identity" {
    defaults = { account_id = "123456789012" }
  }
  mock_data "aws_ssm_parameter" {
    defaults = { value = "ami-0123456789abcdef0" }
  }
  mock_data "aws_subnet" {
    defaults = { vpc_id = "vpc-12345678", availability_zone = "us-east-1a", map_public_ip_on_launch = false }
  }
  mock_data "aws_lb_target_group" {
    defaults = { target_type = "instance", port = 8000 }
  }
  mock_resource "aws_vpc" {
    defaults = { id = "vpc-12345678" }
  }
  mock_resource "aws_lb_target_group" {
    defaults = { arn = "arn:aws:elasticloadbalancing:us-east-1:123456789012:targetgroup/test/1234567890123456" }
  }
  mock_resource "aws_lb" {
    defaults = { arn = "arn:aws:elasticloadbalancing:us-east-1:123456789012:loadbalancer/app/test/1234567890123456" }
  }
  mock_resource "aws_launch_template" {
    defaults = { id = "lt-0123456789abcdef0", latest_version = 1 }
  }
  mock_resource "aws_autoscaling_group" {
    defaults = { arn = "arn:aws:autoscaling:us-east-1:123456789012:autoScalingGroup:11111111-1111-1111-1111-111111111111:autoScalingGroupName/test" }
  }
  mock_resource "aws_iam_policy" {
    defaults = { arn = "arn:aws:iam::123456789012:policy/test-policy" }
  }
  mock_resource "aws_iam_role" {
    defaults = { arn = "arn:aws:iam::123456789012:role/test-role" }
  }
  mock_resource "aws_ecs_task_definition" {
    defaults = { arn = "arn:aws:ecs:us-east-1:123456789012:task-definition/test:1" }
  }
  mock_resource "aws_ecs_cluster" {
    defaults = {
      id  = "arn:aws:ecs:us-east-1:123456789012:cluster/fastapi-cluster"
      arn = "arn:aws:ecs:us-east-1:123456789012:cluster/fastapi-cluster"
    }
  }
  mock_resource "aws_ecr_repository" {
    defaults = {
      repository_url = "123456789012.dkr.ecr.us-east-1.amazonaws.com/elasticscan-staging"
      arn            = "arn:aws:ecr:us-east-1:123456789012:repository/elasticscan-staging"
    }
  }
  mock_resource "aws_ssm_parameter" {
    defaults = { arn = "arn:aws:ssm:us-east-1:123456789012:parameter/test/config" }
  }
  mock_resource "aws_secretsmanager_secret" {
    defaults = { arn = "arn:aws:secretsmanager:us-east-1:123456789012:secret:test/db-AbCdEf" }
  }
}

override_data {
  target = module.alb.data.aws_subnet.public[1]
  values = { vpc_id = "vpc-12345678", availability_zone = "us-east-1b", map_public_ip_on_launch = false }
}

override_resource {
  target = module.app_config.aws_secretsmanager_secret.this["KC_BOOTSTRAP_ADMIN_PASSWORD"]
  values = { arn = "arn:aws:secretsmanager:us-east-1:123456789012:secret:test/keycloak-AbCdEf" }
}

variables {
  app_parameters = {
    PGHOST        = "db.test.invalid"
    OIDC_ISSUER   = "https://auth.test.invalid/realms/elasticscan"
    OIDC_JWKS_URL = "https://auth.test.invalid/realms/elasticscan/certs"
    SNS_TOPIC_ARN = "arn:aws:sns:us-east-1:123456789012:test"
    SQS_QUEUE_URL = "https://sqs.us-east-1.amazonaws.com/123456789012/test"
    SQS_DLQ_URL   = "https://sqs.us-east-1.amazonaws.com/123456789012/test-dlq"
  }
  app_secrets = {
    POSTGRES_PASSWORD           = "test-only-database-password"
    KC_BOOTSTRAP_ADMIN_PASSWORD = "test-only-admin-password"
  }
}

run "integrated_bootstrap" {
  command = apply

  assert {
    condition     = output.api_log_group_name == null
    error_message = "Restricted staging defaults must not create an API CloudWatch log group."
  }

  assert {
    condition     = alltrue([for name in ["PGDATABASE", "PGUSER", "PGPASSWORD", "PGHOST", "OIDC_ISSUER"] : contains([for entry in output.api_ecs_secrets : entry.name], name)])
    error_message = "The API must receive runtime database aliases and trusted identity configuration."
  }
  assert {
    condition     = alltrue([for name in ["KC_BOOTSTRAP_ADMIN_PASSWORD", "WORKER_LEASE_SECONDS", "SNS_TOPIC_ARN", "POSTGRES_PASSWORD", "AWS_ACCESS_KEY_ID"] : !contains([for entry in output.api_ecs_secrets : entry.name], name)])
    error_message = "Admin credentials, worker settings, raw database aliases and emulator credentials must not be injected into the API."
  }
  assert {
    condition     = !contains([for entry in output.api_ecs_secrets : entry.valueFrom], "arn:aws:secretsmanager:us-east-1:123456789012:secret:test/keycloak-AbCdEf")
    error_message = "The Keycloak administrator secret ARN must not reach the API."
  }
  assert {
    condition     = output.cluster_name == "fastapi-cluster" && output.repository_url == "123456789012.dkr.ecr.us-east-1.amazonaws.com/elasticscan-staging"
    error_message = "The root must expose the created cluster and image push destination."
  }
}

run "reject_no_replacement_capacity" {
  command = plan
  variables { api_desired_count = 3 }
  expect_failures = [var.api_desired_count]
}

run "reject_database_alias_override" {
  command = plan
  variables {
    app_secrets = { POSTGRES_PASSWORD = "test-only", PGPASSWORD = "test-only-conflicting-alias" }
  }
  expect_failures = [var.app_secrets]
}

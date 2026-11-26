mock_provider "aws" {}

variables {
  path_prefix = "/elasticscan/test/api"
}

run "mixed_bulk_configuration" {
  command = apply

  variables {
    parameters = {
      LOG_LEVEL    = "INFO"
      LEGACY_TOKEN = "test-only-ssm-value"
    }
    secure_parameter_names = ["LEGACY_TOKEN"]
    secrets                = { API_KEY = "test-only-secret" }
    ssm_kms_key_arn        = "arn:aws:kms:eu-west-1:123456789012:key/11111111-1111-1111-1111-111111111111"
  }

  assert {
    condition     = aws_ssm_parameter.this["LOG_LEVEL"].type == "String" && aws_ssm_parameter.this["LEGACY_TOKEN"].type == "SecureString"
    error_message = "Ordinary and encrypted parameters must retain their configured storage types."
  }

  assert {
    condition     = toset([for entry in output.ecs_secrets : entry.name]) == toset(["LOG_LEVEL", "LEGACY_TOKEN", "API_KEY"])
    error_message = "ECS configuration must include both storage services without dropping environment names."
  }

  assert {
    condition     = length(jsondecode(output.execution_role_policy_json).Statement) == 3
    error_message = "The execution role needs SSM, Secrets Manager, and configured KMS permissions."
  }

  assert {
    condition     = !strcontains(jsonencode(output.ecs_secrets), "test-only-")
    error_message = "ECS references must not contain plaintext configuration values."
  }
}

run "empty_configuration" {
  command = plan

  assert {
    condition     = length(output.ecs_secrets) == 0 && output.execution_role_policy_json == null
    error_message = "Empty maps must not produce injection references or an unusable empty IAM policy."
  }
}

run "reject_duplicate_environment_name" {
  command = plan

  variables {
    parameters = { API_KEY = "test-only-value" }
    secrets    = { API_KEY = "test-only-value" }
  }

  expect_failures = [var.secrets]
}

run "reject_unknown_secure_parameter" {
  command = plan

  variables {
    parameters             = { LOG_LEVEL = "INFO" }
    secure_parameter_names = ["MISSING"]
  }

  expect_failures = [var.secure_parameter_names]
}

run "reject_invalid_environment_name" {
  command = plan

  variables {
    parameters = { "BAD-NAME" = "test-only-value" }
  }

  expect_failures = [var.parameters]
}

run "reject_empty_ssm_value" {
  command = plan

  variables {
    parameters = { EMPTY = "" }
  }

  expect_failures = [var.parameters]
}

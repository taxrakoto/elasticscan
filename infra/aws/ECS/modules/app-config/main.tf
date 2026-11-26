locals {
  # Only names are made nonsensitive for resource addresses, never values.
  parameter_names = nonsensitive(toset(keys(var.parameters)))
  secret_names    = nonsensitive(toset(keys(var.secrets)))
}

resource "aws_ssm_parameter" "this" {
  for_each = local.parameter_names

  name        = "${var.path_prefix}/${each.key}"
  description = "Environment variable ${each.key} for ${var.path_prefix}"
  type        = contains(var.secure_parameter_names, each.key) ? "SecureString" : "String"
  value       = var.parameters[each.key]
  key_id      = contains(var.secure_parameter_names, each.key) ? var.ssm_kms_key_arn : null
  tier        = "Standard"
  tags        = var.tags
}

resource "aws_secretsmanager_secret" "this" {
  for_each = local.secret_names

  name                    = "${var.path_prefix}/${each.key}"
  description             = "Environment variable ${each.key} for ${var.path_prefix}"
  kms_key_id              = var.secrets_kms_key_arn
  recovery_window_in_days = var.secret_recovery_window_in_days
  tags                    = var.tags
}

resource "aws_secretsmanager_secret_version" "this" {
  for_each = local.secret_names

  secret_id     = aws_secretsmanager_secret.this[each.key].id
  secret_string = var.secrets[each.key]
}

locals {
  execution_role_statements = concat(
    length(local.parameter_names) > 0 ? [{
      Effect   = "Allow"
      Action   = ["ssm:GetParameters"]
      Resource = [for name in sort(tolist(local.parameter_names)) : aws_ssm_parameter.this[name].arn]
    }] : [],
    length(local.secret_names) > 0 ? [{
      Effect   = "Allow"
      Action   = ["secretsmanager:GetSecretValue"]
      Resource = [for name in sort(tolist(local.secret_names)) : aws_secretsmanager_secret.this[name].arn]
    }] : [],
    length(var.secure_parameter_names) > 0 && var.ssm_kms_key_arn != null ? [{
      Effect   = "Allow"
      Action   = ["kms:Decrypt"]
      Resource = [var.ssm_kms_key_arn]
    }] : [],
    length(local.secret_names) > 0 && var.secrets_kms_key_arn != null ? [{
      Effect   = "Allow"
      Action   = ["kms:Decrypt"]
      Resource = [var.secrets_kms_key_arn]
    }] : []
  )
}

variable "path_prefix" {
  description = "Application/environment namespace, for example /elasticscan/staging/api, without a trailing slash."
  type        = string

  validation {
    condition     = can(regex("^/[a-zA-Z0-9_.-]+(/[a-zA-Z0-9_.-]+)*$", var.path_prefix)) && !can(regex("(?i)^/(aws|ssm)", var.path_prefix))
    error_message = "Use a leading slash and nonempty path segments containing letters, numbers, underscores, dots or hyphens; do not use an AWS/SSM reserved prefix."
  }
}

variable "parameters" {
  description = "Bulk environment variable name/value map for SSM Parameter Store. Values are hidden in plans but stored in state."
  type        = map(string)
  sensitive   = true
  nullable    = false
  default     = {}

  validation {
    condition     = alltrue([for name, value in var.parameters : can(regex("^[a-zA-Z_][a-zA-Z0-9_]*$", name)) && try(length(value) > 0, false)])
    error_message = "SSM entries must have valid environment variable names and nonempty string values. AWS SSM does not support empty values."
  }
}

variable "secrets" {
  description = "Bulk environment variable name/value map for Secrets Manager. Values are hidden in plans but stored in state."
  type        = map(string)
  sensitive   = true
  nullable    = false
  default     = {}

  validation {
    condition     = alltrue([for name, value in var.secrets : can(regex("^[a-zA-Z_][a-zA-Z0-9_]*$", name)) && try(length(value) > 0, false)])
    error_message = "Secret entries must have valid environment variable names and nonempty string values."
  }

  validation {
    condition     = length(setintersection(toset(keys(var.parameters)), toset(keys(var.secrets)))) == 0
    error_message = "An environment variable may appear in parameters or secrets, but not both."
  }
}

variable "secure_parameter_names" {
  description = "Parameter names to store as SSM SecureString rather than String. Names must exist in parameters."
  type        = set(string)
  default     = []

  validation {
    condition     = length(setsubtract(var.secure_parameter_names, toset(keys(var.parameters)))) == 0
    error_message = "Every secure_parameter_names entry must exist in parameters."
  }
}

variable "ssm_kms_key_arn" {
  description = "Optional customer-managed KMS key ARN for SecureString parameters; otherwise uses the AWS default."
  type        = string
  default     = null
}

variable "secrets_kms_key_arn" {
  description = "Optional customer-managed KMS key ARN for Secrets Manager; otherwise uses the AWS default."
  type        = string
  default     = null
}

variable "secret_recovery_window_in_days" {
  description = "Secrets Manager recovery window when a secret is deleted."
  type        = number
  default     = 30

  validation {
    condition     = var.secret_recovery_window_in_days >= 7 && var.secret_recovery_window_in_days <= 30 && floor(var.secret_recovery_window_in_days) == var.secret_recovery_window_in_days
    error_message = "secret_recovery_window_in_days must be an integer between 7 and 30."
  }
}

variable "tags" {
  description = "Tags applied to parameters and secrets."
  type        = map(string)
  default     = {}
}

variable "name" {
  description = "Resource name prefix and ECR repository name."
  type        = string
  validation {
    condition     = can(regex("^[a-z][a-z0-9-]{0,30}[a-z0-9]$", var.name))
    error_message = "Use 2-32 lowercase letters, numbers or hyphens, starting with a letter and ending with a letter/number."
  }
}

variable "cluster_name" {
  description = "Cluster to create; must exactly match the ASG bootstrap cluster_name."
  type        = string
  validation {
    condition     = can(regex("^[a-zA-Z0-9_-]{1,255}$", var.cluster_name))
    error_message = "cluster_name must contain 1-255 letters, numbers, underscores or hyphens."
  }
}

variable "autoscaling_group_arn" {
  description = "Existing, initially empty ECS host ASG ARN. It must enable scale-in protection."
  type        = string
}

variable "target_group_arn" {
  description = "Instance target group already attached to the ASG; ECS will not register targets in it."
  type        = string
}

variable "image_tag" {
  description = "Unique immutable release tag in this module's ECR repository. Push before setting desired_count above zero."
  type        = string
  default     = "bootstrap"
  validation {
    condition     = can(regex("^[a-zA-Z0-9_][a-zA-Z0-9_.-]{0,127}$", var.image_tag)) && var.image_tag != "latest"
    error_message = "Use a valid unique image tag rather than latest."
  }
}

variable "image_digest" {
  description = "Optional sha256 digest in this repository; overrides image_tag for a pinned deployment."
  type        = string
  default     = null
  validation {
    condition     = var.image_digest == null || can(regex("^sha256:[0-9a-f]{64}$", var.image_digest))
    error_message = "Use null or a sha256 digest with 64 lowercase hexadecimal characters."
  }
}

variable "desired_count" {
  description = "API replica count. Zero bootstraps ECR without trying to pull an image. Each replica needs its own EC2 host."
  type        = number
  default     = 0
  validation {
    condition     = var.desired_count >= 0 && floor(var.desired_count) == var.desired_count
    error_message = "desired_count must be a nonnegative integer."
  }
}

variable "container_port" {
  description = "Fixed container and host TCP port; must match the existing ALB target group and host SG."
  type        = number
  default     = 8000
  validation {
    condition     = var.container_port >= 1 && var.container_port <= 65535 && floor(var.container_port) == var.container_port
    error_message = "container_port must be an integer between 1 and 65535."
  }
}

variable "cpu" {
  description = "Task CPU units (1024 = one vCPU)."
  type        = number
  default     = 256
  validation {
    condition     = var.cpu > 0 && floor(var.cpu) == var.cpu
    error_message = "cpu must be a positive integer."
  }
}

variable "memory" {
  description = "Task hard memory limit in MiB; leave host capacity for ECS agent and OS."
  type        = number
  default     = 512
  validation {
    condition     = var.memory > 0 && floor(var.memory) == var.memory
    error_message = "memory must be a positive integer."
  }
}

variable "environment" {
  description = "Plain nonsecret environment values. Use secrets for SSM/Secrets Manager references."
  type        = map(string)
  default     = {}
  validation {
    condition     = alltrue([for name in keys(var.environment) : can(regex("^[a-zA-Z_][a-zA-Z0-9_]*$", name))])
    error_message = "Plain environment entries must use valid environment variable names."
  }
}

variable "secrets" {
  description = "ECS name/valueFrom references. Supply only the values this API needs, not administrator secrets."
  type = list(object({
    name      = string
    valueFrom = string
  }))
  default = []
  validation {
    condition     = length(distinct([for item in var.secrets : item.name])) == length(var.secrets) && alltrue([for item in var.secrets : can(regex("^[a-zA-Z_][a-zA-Z0-9_]*$", item.name)) && can(regex("^arn:[^:]+:(ssm|secretsmanager):[^:]+:[0-9]{12}:", item.valueFrom))])
    error_message = "Secret references need unique environment names and full SSM or Secrets Manager ARNs."
  }
  validation {
    condition     = length(setintersection(toset(keys(var.environment)), toset([for item in var.secrets : item.name]))) == 0
    error_message = "An environment name cannot appear in both environment and secrets."
  }
}

variable "kms_key_arns" {
  description = "Customer-managed KMS keys used by the injected secrets; key policies must also permit the execution role."
  type        = set(string)
  default     = []
}

variable "task_role_policy_json" {
  description = "Optional application permissions document used to create and attach a customer-managed policy. No application AWS permissions are granted by default."
  type        = string
  default     = null
  validation {
    condition     = var.task_role_policy_json == null || can(jsondecode(var.task_role_policy_json))
    error_message = "task_role_policy_json must be null or valid JSON."
  }
}

variable "enable_cloudwatch_logs" {
  description = "Create a CloudWatch log group and send container logs to it; false uses bounded local Docker logs."
  type        = bool
  default     = true
}

variable "enable_container_insights" {
  description = "Enable Container Insights telemetry, which can also generate CloudWatch logs and charges."
  type        = bool
  default     = true
}

variable "log_retention_days" {
  description = "CloudWatch log retention in days."
  type        = number
  default     = 30
}

variable "tags" {
  description = "Tags applied to supported resources."
  type        = map(string)
  default     = {}
}

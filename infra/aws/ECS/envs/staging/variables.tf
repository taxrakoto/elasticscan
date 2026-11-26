variable "aws_region" {
  description = "AWS deployment region; also used for AWS_DEFAULT_REGION in app configuration."
  type        = string
  default     = "us-east-1"
}

variable "cluster_name" {
  description = "Name of the future ECS cluster. No cluster is created by this root module."
  type        = string
  default     = "fastapi-cluster"
}

variable "vpc_cidr" {
  description = "IPv4 /16 block, subdivided into public and private /24 subnets."
  type        = string
  default     = "10.0.0.0/16"

  validation {
    condition     = can(cidrnetmask(var.vpc_cidr)) && can(regex("/16$", var.vpc_cidr))
    error_message = "Use a valid IPv4 /16 CIDR block."
  }
}

variable "instance_type" {
  description = "EC2 host type compatible with the x86_64 ECS-optimized AMI."
  type        = string
  default     = "t3.small"
}

variable "ami_id" {
  description = "Optional reviewed ECS-optimized AMI ID; null uses the AWS recommended AL2023 image."
  type        = string
  default     = null
}

variable "asg_max_size" {
  description = "Host capacity ceiling for the future ECS capacity provider."
  type        = number
  default     = 3
}

variable "listener_port" {
  description = "Public ALB listener port. Use 443 with HTTPS for an application deployment."
  type        = number
  default     = 80
}

variable "listener_protocol" {
  description = "HTTP or HTTPS; HTTPS also requires certificate_arn."
  type        = string
  default     = "HTTP"
}

variable "certificate_arn" {
  description = "Optional ACM certificate for HTTPS in this region."
  type        = string
  default     = null
}

variable "allowed_ipv4_cidrs" {
  description = "Client CIDRs allowed on the ALB listener."
  type        = set(string)
  default     = ["0.0.0.0/0"]
}

variable "app_parameters" {
  description = "Staging replacements and overrides for nonsecret .env.example settings."
  type        = map(string)
  sensitive   = true
  nullable    = false

  validation {
    condition = alltrue([for name in [
      "PGHOST", "OIDC_ISSUER", "OIDC_JWKS_URL", "SNS_TOPIC_ARN", "SQS_QUEUE_URL", "SQS_DLQ_URL"
    ] : try(length(trimspace(var.app_parameters[name])) > 0, false)])
    error_message = "Supply nonempty staging PGHOST, OIDC_ISSUER, OIDC_JWKS_URL, SNS_TOPIC_ARN, SQS_QUEUE_URL, and SQS_DLQ_URL values."
  }
}

variable "app_secrets" {
  description = "Real staging secret values; POSTGRES_PASSWORD is required. Never commit values."
  type        = map(string)
  sensitive   = true
  nullable    = false

  validation {
    condition     = try(length(var.app_secrets["POSTGRES_PASSWORD"]) > 0, false)
    error_message = "Supply a nonempty POSTGRES_PASSWORD in app_secrets."
  }
}

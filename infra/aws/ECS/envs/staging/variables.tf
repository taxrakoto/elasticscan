variable "aws_region" {
  description = "AWS deployment region; also used for AWS_DEFAULT_REGION in app configuration."
  type        = string
  default     = "us-east-1"
}

variable "cluster_name" {
  description = "ECS cluster name, shared by the cluster resource and EC2 host bootstrap."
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
  description = "Host capacity ceiling; allow at least one spare host for rolling API replacements."
  type        = number
  default     = 3
}

variable "enable_cloudwatch_logging" {
  description = "Enable API CloudWatch log shipping; disabled for restricted lab deployment permissions."
  type        = bool
  default     = false
}

variable "enable_container_insights" {
  description = "Keep true to match the existing cluster's enabled setting; changing it requires ecs:UpdateCluster."
  type        = bool
  default     = true
}

variable "api_image_tag" {
  description = "Immutable release tag pushed to this environment's ECR repository."
  type        = string
  default     = "bootstrap"
}

variable "api_image_digest" {
  description = "Optional sha256 image digest in this repository, overriding api_image_tag."
  type        = string
  default     = null
}

variable "api_desired_count" {
  description = "API replicas; keep zero until the image and application dependencies are ready."
  type        = number
  default     = 0

  validation {
    condition     = var.api_desired_count >= 0 && floor(var.api_desired_count) == var.api_desired_count
    error_message = "api_desired_count must be a nonnegative integer."
  }

  validation {
    condition     = var.api_desired_count == 0 || var.asg_max_size >= var.api_desired_count + 1
    error_message = "asg_max_size must allow at least one spare host beyond api_desired_count for rolling deployments."
  }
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

  validation {
    condition     = length(setintersection(toset(keys(var.app_parameters)), toset(["PGDATABASE", "PGUSER", "PGPASSWORD"]))) == 0
    error_message = "Configure POSTGRES_DB/POSTGRES_USER/POSTGRES_PASSWORD; their PGDATABASE/PGUSER/PGPASSWORD aliases are generated automatically."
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

  validation {
    condition     = length(setintersection(toset(keys(var.app_secrets)), toset(["PGDATABASE", "PGUSER", "PGPASSWORD"]))) == 0
    error_message = "Use POSTGRES_PASSWORD rather than an automatically generated PG* database alias."
  }
}

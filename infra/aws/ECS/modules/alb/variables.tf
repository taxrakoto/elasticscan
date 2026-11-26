variable "name" {
  description = "ALB name and resource tag prefix (1-32 alphanumeric or hyphen characters)."
  type        = string

  validation {
    condition     = can(regex("^[a-zA-Z0-9]([a-zA-Z0-9-]{0,30}[a-zA-Z0-9])?$", var.name)) && !startswith(var.name, "internal-")
    error_message = "name must be 1-32 alphanumeric/hyphen characters, without edge hyphens or the internal- prefix."
  }
}

variable "vpc_id" {
  description = "VPC containing the ALB and its private targets."
  type        = string
}

variable "public_subnet_ids" {
  description = "ALB public subnets; supply at least two in distinct Availability Zones with IGW routing."
  type        = list(string)

  validation {
    condition     = length(distinct(var.public_subnet_ids)) >= 2
    error_message = "Supply at least two distinct public subnet IDs."
  }
}

variable "private_subnet_ids" {
  description = "Private subnet IDs for ASG instance placement; the ASG registers instance targets."
  type        = list(string)

  validation {
    condition     = length(var.private_subnet_ids) > 0
    error_message = "Supply at least one private subnet for the EC2 instance targets."
  }
}

variable "listener_port" {
  description = "Public TCP listener port; also used by the ALB inbound security rule."
  type        = number
  default     = 80

  validation {
    condition     = var.listener_port >= 1 && var.listener_port <= 65535 && floor(var.listener_port) == var.listener_port
    error_message = "listener_port must be an integer between 1 and 65535."
  }
}

variable "listener_protocol" {
  description = "Public listener protocol: HTTP or HTTPS. HTTPS requires certificate_arn."
  type        = string
  default     = "HTTP"

  validation {
    condition     = contains(["HTTP", "HTTPS"], var.listener_protocol)
    error_message = "listener_protocol must be HTTP or HTTPS."
  }
}

variable "certificate_arn" {
  description = "ACM certificate ARN for an HTTPS listener, in the ALB's region."
  type        = string
  default     = null
}

variable "allowed_ipv4_cidrs" {
  description = "IPv4 client CIDRs allowed to reach the public listener."
  type        = set(string)
  default     = ["0.0.0.0/0"]

  validation {
    condition     = length(var.allowed_ipv4_cidrs) > 0 && alltrue([for cidr in var.allowed_ipv4_cidrs : can(cidrnetmask(cidr))])
    error_message = "Supply at least one valid IPv4 client CIDR."
  }
}

variable "target_port" {
  description = "Fixed EC2 host TCP port; used for forwarding, health checks, and target ingress."
  type        = number
  default     = 8000

  validation {
    condition     = var.target_port >= 1 && var.target_port <= 65535 && floor(var.target_port) == var.target_port
    error_message = "target_port must be an integer between 1 and 65535."
  }
}

variable "target_protocol" {
  description = "Protocol used between the ALB and private targets: HTTP or HTTPS."
  type        = string
  default     = "HTTP"

  validation {
    condition     = contains(["HTTP", "HTTPS"], var.target_protocol)
    error_message = "target_protocol must be HTTP or HTTPS."
  }
}

variable "health_check_path" {
  description = "Application health check path on the target port."
  type        = string
  default     = "/health/live"

  validation {
    condition     = startswith(var.health_check_path, "/")
    error_message = "health_check_path must begin with /."
  }
}

variable "enable_deletion_protection" {
  description = "Prevent ALB deletion until explicitly disabled."
  type        = bool
  default     = true
}

variable "tags" {
  description = "Additional resource tags; resource-specific Name tags take precedence."
  type        = map(string)
  default     = {}
}

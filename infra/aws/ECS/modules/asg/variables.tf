variable "name" {
  description = "Name prefix for the ASG, launch template, and host IAM resources."
  type        = string

  validation {
    condition     = can(regex("^[a-zA-Z0-9][a-zA-Z0-9-]{0,31}$", var.name))
    error_message = "name must contain 1-32 alphanumeric or hyphen characters, starting with an alphanumeric character."
  }
}

variable "cluster_name" {
  description = "Name of the existing ECS cluster that the EC2 hosts will join."
  type        = string

  validation {
    condition     = can(regex("^[a-zA-Z0-9_-]{1,255}$", var.cluster_name))
    error_message = "cluster_name must contain 1-255 letters, numbers, underscores, or hyphens."
  }
}

variable "private_subnet_ids" {
  description = "Private subnet IDs for the ASG; provide NAT or VPC endpoint connectivity for ECS and ECR."
  type        = list(string)

  validation {
    condition     = length(var.private_subnet_ids) > 0
    error_message = "At least one private subnet is required."
  }
}

variable "security_group_ids" {
  description = "Host security groups, including module.alb.target_security_group_id for ALB instance traffic."
  type        = list(string)

  validation {
    condition     = length(var.security_group_ids) > 0
    error_message = "At least one host security group is required."
  }
}

variable "target_group_arns" {
  description = "Instance-type ALB/NLB target group ARNs attached to the ASG."
  type        = set(string)

  validation {
    condition     = length(var.target_group_arns) > 0
    error_message = "At least one instance target group ARN is required."
  }
}

variable "instance_type" {
  description = "EC2 instance type; its architecture must match the selected AMI. Default AMI is x86_64."
  type        = string
  default     = "t3.small"
}

variable "ami_ssm_parameter" {
  description = "AWS public SSM parameter containing the recommended ECS-optimized AMI ID."
  type        = string
  default     = "/aws/service/ecs/optimized-ami/amazon-linux-2023/recommended/image_id"
}

variable "ami_id" {
  description = "Optional pinned ECS-optimized AMI ID. When set, skips the SSM AMI lookup."
  type        = string
  default     = null

  validation {
    condition     = var.ami_id == null || can(regex("^ami-[0-9a-f]+$", var.ami_id))
    error_message = "ami_id must be null or a valid AMI ID."
  }
}

variable "min_size" {
  description = "Minimum number of EC2 hosts; zero supports an initially empty capacity provider ASG."
  type        = number
  default     = 0

  validation {
    condition     = var.min_size >= 0 && floor(var.min_size) == var.min_size
    error_message = "min_size must be a nonnegative integer."
  }
}

variable "max_size" {
  description = "Maximum EC2 host count; must be positive for ECS capacity provider scaling."
  type        = number
  default     = 3

  validation {
    condition     = var.max_size > 0 && floor(var.max_size) == var.max_size
    error_message = "max_size must be a positive integer."
  }
}

variable "desired_capacity" {
  description = "Initial EC2 host count. Subsequent changes are owned by ECS managed scaling, not Terraform."
  type        = number
  default     = 0

  validation {
    condition     = var.desired_capacity >= 0 && floor(var.desired_capacity) == var.desired_capacity
    error_message = "desired_capacity must be a nonnegative integer."
  }
}

variable "protect_from_scale_in" {
  description = "Enable instance scale-in protection, required when the ECS capacity provider uses managed termination protection."
  type        = bool
  default     = true
}

variable "tags" {
  description = "Additional tags; ASG tags propagate to instances and resource Name tags take precedence."
  type        = map(string)
  default     = {}
}

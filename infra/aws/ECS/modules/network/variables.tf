variable "name" {
  description = "Prefix used in resource Name tags."
  type        = string

  validation {
    condition     = length(trimspace(var.name)) > 0
    error_message = "name must not be empty."
  }
}

variable "vpc_cidr" {
  description = "IPv4 CIDR block for the VPC."
  type        = string

  validation {
    condition     = can(cidrnetmask(var.vpc_cidr))
    error_message = "vpc_cidr must be a valid IPv4 CIDR block."
  }
}

variable "public_subnets" {
  description = "Public subnets keyed by stable names, with an IPv4 CIDR and Availability Zone."
  type = map(object({
    cidr_block        = string
    availability_zone = string
  }))

  validation {
    condition     = length(var.public_subnets) > 0
    error_message = "At least one public subnet is required to host the NAT gateway."
  }

  validation {
    condition     = alltrue([for subnet in values(var.public_subnets) : can(cidrnetmask(subnet.cidr_block))])
    error_message = "Every public subnet must have a valid IPv4 CIDR block."
  }
}

variable "private_subnets" {
  description = "Private subnets keyed by stable names, with an IPv4 CIDR and Availability Zone. May be empty."
  type = map(object({
    cidr_block        = string
    availability_zone = string
  }))
  default = {}

  validation {
    condition     = alltrue([for subnet in values(var.private_subnets) : can(cidrnetmask(subnet.cidr_block))])
    error_message = "Every private subnet must have a valid IPv4 CIDR block."
  }
}

variable "nat_public_subnet_key" {
  description = "Key in public_subnets identifying the subnet that hosts the single NAT gateway."
  type        = string
}

variable "tags" {
  description = "Additional tags applied to all resources. Resource-specific Name tags take precedence."
  type        = map(string)
  default     = {}
}

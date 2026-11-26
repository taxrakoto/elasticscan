output "alb_arn" {
  description = "ARN of the public Application Load Balancer."
  value       = aws_lb.this.arn
}

output "alb_dns_name" {
  description = "ALB DNS name, without a protocol prefix."
  value       = aws_lb.this.dns_name
}

output "alb_zone_id" {
  description = "ALB canonical hosted zone ID for Route 53 alias records."
  value       = aws_lb.this.zone_id
}

output "listener_arn" {
  description = "Listener ARN, usable for additional routing rules."
  value       = aws_lb_listener.this.arn
}

output "target_group_arn" {
  description = "Instance target group ARN to attach through the ASG target_group_arns argument."
  value       = aws_lb_target_group.this.arn
}

output "alb_security_group_id" {
  description = "Security group attached to the ALB."
  value       = aws_security_group.alb.id
}

output "target_security_group_id" {
  description = "Security group to attach to EC2 instances through the ASG launch template."
  value       = aws_security_group.targets.id
}

output "private_subnet_ids" {
  description = "Private subnets to pass to the ASG vpc_zone_identifier argument."
  value       = var.private_subnet_ids
}

output "target_port" {
  description = "Fixed EC2 host port on which registered instances must serve the application."
  value       = var.target_port
}

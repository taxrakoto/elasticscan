output "autoscaling_group_arn" {
  description = "ASG ARN for the ECS capacity provider auto_scaling_group_provider block."
  value       = aws_autoscaling_group.this.arn
}

output "autoscaling_group_name" {
  description = "Generated ASG name."
  value       = aws_autoscaling_group.this.name
}

output "launch_template_id" {
  description = "ID of the ECS host launch template."
  value       = aws_launch_template.this.id
}

output "launch_template_version" {
  description = "Launch template version selected by the ASG for new instances."
  value       = aws_launch_template.this.latest_version
}

output "ami_id" {
  description = "Selected ECS-optimized AMI ID."
  value       = aws_launch_template.this.image_id
}

output "instance_role_arn" {
  description = "EC2 host IAM role ARN; application secrets access belongs to ECS workload roles."
  value       = aws_iam_role.host.arn
}

output "instance_profile_name" {
  description = "EC2 host instance profile name."
  value       = aws_iam_instance_profile.host.name
}

output "vpc_id" {
  value = module.network.vpc_id
}

output "public_subnet_ids" {
  value = module.network.public_subnet_ids
}

output "private_subnet_ids" {
  value = module.network.private_subnet_ids
}

output "alb_dns_name" {
  value = module.alb.alb_dns_name
}

output "target_group_arn" {
  value = module.alb.target_group_arn
}

output "host_security_group_id" {
  value = module.alb.target_security_group_id
}

output "autoscaling_group_arn" {
  description = "ASG attached to the ECS capacity provider."
  value       = module.asg.autoscaling_group_arn
}

output "cluster_name" {
  description = "Created ECS cluster name, also embedded in EC2 host user data."
  value       = module.ecs.cluster_name
}

output "parameter_arns" {
  value = module.app_config.parameter_arns
}

output "secret_arns" {
  value = module.app_config.secret_arns
}

output "ecs_secrets" {
  description = "References for future tasks, including libpq aliases for POSTGRES_*; select only entries each workload needs."
  value = concat(module.app_config.ecs_secrets, [
    for entry in module.app_config.ecs_secrets : {
      name      = local.database_environment_aliases[entry.name]
      valueFrom = entry.valueFrom
    } if contains(keys(local.database_environment_aliases), entry.name)
  ])
}

output "execution_role_policy_json" {
  description = "Read policy for all stored configuration; the API role instead receives its narrower selected-entry policy."
  value       = module.app_config.execution_role_policy_json
}

output "repository_url" {
  description = "ECR repository URL used for Docker image pushes."
  value       = module.ecs.repository_url
}

output "ecs_service_name" {
  value = module.ecs.service_name
}

output "capacity_provider_name" {
  value = module.ecs.capacity_provider_name
}

output "task_definition_arn" {
  value = module.ecs.task_definition_arn
}

output "api_ecs_secrets" {
  description = "Exact name/ARN references injected into the API, with PostgreSQL aliases and no administrator secrets."
  value       = local.api_ecs_secrets
}

output "api_execution_role_arn" {
  value = module.ecs.execution_role_arn
}

output "api_task_role_arn" {
  value = module.ecs.task_role_arn
}

output "api_log_group_name" {
  value = module.ecs.log_group_name
}

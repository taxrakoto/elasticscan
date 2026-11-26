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
  description = "Use when adding the ECS capacity provider later."
  value       = module.asg.autoscaling_group_arn
}

output "cluster_name" {
  description = "Future cluster name embedded in host user data; no ECS cluster exists yet."
  value       = var.cluster_name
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
  description = "Injection read policy for a future ECS task execution role."
  value       = module.app_config.execution_role_policy_json
}

output "parameter_arns" {
  description = "SSM parameter ARNs keyed by environment variable name; no values."
  value       = { for name, parameter in aws_ssm_parameter.this : name => parameter.arn }
}

output "secret_arns" {
  description = "Secrets Manager ARNs keyed by environment variable name; no values."
  value       = { for name, secret in aws_secretsmanager_secret.this : name => secret.arn }
  depends_on  = [aws_secretsmanager_secret_version.this]
}

output "ecs_secrets" {
  description = "Name/valueFrom references for the ECS container definition secrets field; contains no values."
  value = concat(
    [for name in sort(tolist(local.parameter_names)) : {
      name      = name
      valueFrom = aws_ssm_parameter.this[name].arn
    }],
    [for name in sort(tolist(local.secret_names)) : {
      name      = name
      valueFrom = aws_secretsmanager_secret.this[name].arn
    }]
  )
  depends_on = [aws_secretsmanager_secret_version.this]
}

output "execution_role_policy_json" {
  description = "Least-resource-scope read policy for ECS injection, or null for empty maps. Attach to the task execution role."
  value = length(local.execution_role_statements) == 0 ? null : jsonencode({
    Version   = "2012-10-17"
    Statement = local.execution_role_statements
  })
}

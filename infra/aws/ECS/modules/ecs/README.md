# ECS API on EC2 ASG capacity

Creates an ECR repository, ECS cluster, ASG capacity provider and association,
API task definition and replica service, separate execution/application IAM
roles, and an optional CloudWatch log group. This module consumes the existing ASG and
instance target group. It does not create a database, identity provider,
dispatcher, scanner workers, or run Alembic migrations.

The staging root now calls this module alongside its existing network, ALB,
ASG, and app-config modules. The example below describes that integration;
do not add a second copy of those calls or recreate their resources.

## Existing ALB/ASG compatibility

The ASG owns registration of EC2 instances in the ALB target group. The service
therefore has **no ECS load_balancer block**, which would introduce a second
registration owner. The task uses EC2 bridge networking with a fixed host port
(8000 by default). The existing target group must use instance targets and the
same port; the module checks both before registering the task definition.

Each API replica requires a separate host, and placement spreads across
Availability Zones when capacity permits. ALB routing depends on the application
listening on the host port. Empty/new hosts can fail ALB health checks until a
task starts; ECS does not automatically place a task on every ASG instance.
The Dockerfile must listen on container_port (the current image listens on 8000).

Because registration belongs to the ASG, ECS deployment health uses the
container health check, not the ALB health result. The `/health/live` probe checks
the HTTP process; it does not verify database, OIDC, or ALB readiness. Validate
end-to-end routing before sending production traffic. Graceful ALB target
draining is not coordinated with every task-only replacement in this design.
Task-IP or ECS-owned instance registration would provide closer ECS/ALB
integration, but would require changing the agreed registration ownership.

Keep this ASG dedicated to this API service. Its bootstrap cluster name must
match cluster_name. Start with an empty ASG, max_size > 0, scale-in protection
enabled, and no competing host scaling policies. Managed scaling, draining,
and termination protection are enabled on the capacity provider.

## Staging integration example

The following shows the wiring in `infra/aws/ECS/envs/staging`:

```hcl
variable "api_image_tag" {
  type    = string
  default = "bootstrap"
}

variable "api_desired_count" {
  type    = number
  default = 0
}

locals {
  api_configuration_names = toset([
    "POSTGRES_DB", "POSTGRES_USER", "POSTGRES_PASSWORD", "PGHOST", "PGPORT",
    "AWS_DEFAULT_REGION", "OIDC_ISSUER", "OIDC_JWKS_URL", "OIDC_AUDIENCE",
    "OIDC_ALGORITHMS", "OIDC_TEAM_CLAIM", "TARGET_ALLOWED_ORIGINS"
  ])
}

module "ecs" {
  source = "../../modules/ecs"

  name                  = local.name
  cluster_name          = var.cluster_name
  autoscaling_group_arn = module.asg.autoscaling_group_arn
  target_group_arn      = module.alb.target_group_arn
  container_port        = 8000
  image_tag             = var.api_image_tag
  desired_count         = var.api_desired_count

  secrets = [for entry in module.app_config.ecs_secrets : {
    name      = lookup(local.database_environment_aliases, entry.name, entry.name)
    valueFrom = entry.valueFrom
  } if contains(local.api_configuration_names, entry.name)]

  tags = local.tags
}

output "repository_url" {
  value = module.ecs.repository_url
}

output "ecs_service_name" {
  value = module.ecs.service_name
}
```

The API only receives its own configuration and matching read permissions.
Keycloak administrator credentials and worker settings are excluded. If custom
KMS keys encrypt the selected values, pass their ARNs in kms_key_arns and grant
the execution role access in their key policies. No application AWS privileges
are granted by default; task_role_policy_json can supply a reviewed policy when
the application actually needs AWS API calls. Do not pass app-config's broad
read policy when only a subset of its entries is injected.

Role permissions use customer-managed `aws_iam_policy` resources and
`aws_iam_role_policy_attachment` attachments, not inline policies. The host ASG
role already uses an AWS-managed policy attachment. Terraform therefore needs
the playground to allow managed-policy creation/updates and role attachment
(including `iam:CreatePolicy`, `iam:CreatePolicyVersion`, and
`iam:AttachRolePolicy`), rather than `iam:PutRolePolicy`. Playground permissions
still apply; switching policy types does not grant additional authority.
IAM policies are intentionally untagged to avoid `iam:TagPolicy` in the lab.
The calling AWS provider must not inject default_tags for these policies. The
staging provider therefore omits default_tags; modules explicitly tag other
resources as before.

When upgrading, new managed policies are created and attached to the existing
roles. If an inline policy was successfully created by an earlier deployment,
the plan may also remove it, requiring `iam:DeleteRolePolicy`. Review the plan;
do not remove working permissions before the replacement is attached. A failed
PutRolePolicy call does not by itself mean that an inline policy exists.

There is no module dependency cycle: both the ASG and ECS module receive the
cluster name from the root variable. Do not change the ASG call to depend on
module.ecs.cluster_name, because ECS's capacity provider already depends on ASG.
The ASG may exist before the cluster because it initially has zero hosts.

## Create the repository, then push an image

First review/apply the root with api_desired_count = 0. This creates the empty
repository and service without pulling a missing bootstrap image. Image pushes
are performed by you or CI, not Terraform. The repository uses immutable tags,
so choose a fresh release tag for every build.

From the ElasticScan repository root, after adding the root output above:

```sh
repository_url=$(terraform -chdir=infra/aws/ECS/envs/staging output -raw repository_url)
registry=${repository_url%%/*}
release_tag=release-001

aws ecr get-login-password --region us-east-1 |
  docker login --username AWS --password-stdin "$registry"

docker buildx build --platform linux/amd64 --load \
  -f docker/api/Dockerfile -t "$repository_url:$release_tag" .
docker push "$repository_url:$release_tag"
```

Replace the region when deploying elsewhere. The current ASG and task definition
use x86_64; building linux/amd64 also works from an ARM development machine with
buildx emulation configured. Authenticate with a role/profile that has ECR push
permissions; no AWS credentials are placed in the image or task environment.

Then set in the Git-ignored staging terraform.tfvars:

```hcl
api_image_tag     = "release-001"
api_desired_count = 2
```

Review and apply the updated plan. Every replica needs one host; leave ASG
max_size at least desired_count + 1 for rolling replacement. The default staging
maximum of three supports two replicas plus one replacement. Deployments retain
100% of current tasks, allow up to 200%, and enable circuit-breaker rollback.
Insufficient spare capacity can stall a release. The first deployment has no
previous successful version to roll back to. For stronger image pinning, pass
image_digest = "sha256:..." instead of relying on the tag.

Use reviewed staging database and identity endpoints, run migrations separately,
and enable the ALB HTTPS listener before exposing authenticated API traffic.
No complete scan flow exists until dispatcher/worker services and their
permissions, queue resources, and scanner egress restrictions are deployed.

## Runtime and operations

- ECR: immutable tags, AES256 encryption at rest, scan-on-push, and force_delete
  disabled. Review scan findings; scanning does not block deployment by itself.
  Tagged images are not automatically pruned, preserving rollback candidates.
- Separate task execution and application roles. Injection permissions are
  limited to selected SSM/Secrets Manager ARNs and explicitly supplied KMS keys.
  The execution role has repository-scoped image-read and log-stream permissions.
- Existing EC2 hosts also need ECR/logging permissions (provided by this project's
  ECS host managed policy). EC2 awslogs can use the host role without execution
  role override; this module does not alter the requested two-line host user data.
- Container: non-root UID 10001 (matching docker/api/Dockerfile), read-only root,
  writable temporary /tmp, dropped Linux capabilities, init process, and an HTTP
  health check implemented with Python rather than requiring curl in the image.
- Logs: enable_cloudwatch_logs defaults to true in this reusable module, with
  30-day retention and nonblocking delivery. enable_container_insights defaults
  to true independently. The staging root disables application logging through
  enable_cloudwatch_logging, while keeping its separate enable_container_insights
  flag true to match the existing cluster and avoid a denied UpdateCluster call.
  With application logs disabled, no log group or execution-role log permissions
  are created; Docker json-file logs are rotated at 10 MiB with three files.
  Local logs do not survive EC2 replacement and are not shown in CloudWatch.
  Enabling CloudWatch/Insights generates AWS charges. A moved block preserves
  the existing log-group address when upgrading with logging enabled; disabling
  an already managed group schedules its deletion. Review the plan first.
- The service explicitly selects its capacity provider and waits for steady
  state. Desired task count is managed by Terraform; service auto scaling is not
  configured. Host count is managed by the ECS capacity provider.
- Bridge networking uses host security groups. Unlike awsvpc, this does not give
  per-task SG isolation. Restrict host access and metadata reachability as part
  of production hardening. Do not place untrusted scanner workloads on API hosts.
- Secret values are read at task startup. After updating them, trigger a new
  deployment even if their ARN references have not changed. No values are read
  into this module; inputs contain ARNs, not secret contents.
- On teardown, a nonempty ECR repository prevents deletion. Deliberately remove
  images only after deciding retention/rollback requirements. Scale services
  down and coordinate draining before removing capacity providers or ASGs.

## Inputs, outputs and verification

Required: name, cluster_name, autoscaling_group_arn, target_group_arn.
Optional settings are described in variables.tf. Outputs include repository URL
and ARN, cluster name/ARN, provider and service names, task-definition ARN,
IAM role ARNs, and log-group name.

From this module directory, use terraform init, terraform validate and
terraform test. Tests use a mocked AWS provider and dummy references, without
AWS resources. A real deployment still needs an image push and end-to-end checks.

## AWS references

- [EC2 ASG capacity providers](https://docs.aws.amazon.com/AmazonECS/latest/developerguide/asg-capacity-providers.html)
- [Managed termination protection](https://docs.aws.amazon.com/AmazonECS/latest/developerguide/managed-termination-protection.html)
- [Service deployment behavior](https://docs.aws.amazon.com/AmazonECS/latest/developerguide/service_definition_parameters.html)
- [ECS IAM roles](https://docs.aws.amazon.com/AmazonECS/latest/developerguide/security-iam-roles.html)

# Staging ECS deployment

This root module composes `network`, `alb`, `asg`, `app-config`, and `ecs`.
It creates ECR, an ECS cluster, an ASG capacity provider, an API task definition,
and an API service. It does not create a database, Keycloak deployment, SNS topic,
SQS queue, dispatcher, or scanner workers. Supply existing dependency settings
through inputs; storing an endpoint does not provision or validate that service.

## Resources

- VPC with two public and two private subnets across the first two sorted
  available standard Availability Zones in the selected region.
- One internet gateway, one NAT gateway in public subnet `a`, and public/private
  routes. Private subnet `b` shares the NAT in zone `a`.
- Public ALB on port 80 by default, forwarding to an instance target group on
  port 8000. HTTPS is configurable with an existing ACM certificate. Deletion
  protection is enabled.
- ECS-optimized EC2 launch template and an ASG attached to the target group.
  Minimum and initial desired capacity are deliberately zero; maximum is three
  by default. There are no EC2 instances or registered targets initially.
- App configuration in SSM and Secrets Manager under `/elasticscan/staging`.
- ECR repository with immutable tags and image scanning, separate task execution
  and application roles, optional CloudWatch logs, and ECS service deployment rollback.
- ECS cluster using the existing ASG for capacity. API desired task count starts
  at zero so ECR can be created before the first image push.

The cluster name defaults to `fastapi-cluster` and is shared by ECS and the
requested two-line host user data. The initially empty ASG is associated with
its capacity provider before tasks start. ECS owns host scaling and managed
termination protection; Terraform owns the service's desired task count.
The ASG preserves and propagates the `AmazonECSManaged` management tag.

## Configuration from .env.example

`locals.tf` contains a reviewed snapshot of reusable defaults from the repository
`.env.example`; Terraform does not read `.env` or parse dotenv files. Edit the
defaults when the application example changes, or override through `app_parameters`.

| Example settings | Staging handling |
| --- | --- |
| PostgreSQL names, OIDC audience/algorithms/team claim, scanner budgets and worker timing/retries | Carried over as SSM strings |
| AWS_DEFAULT_REGION | Uses the deployment region |
| OIDC issuer/JWKS, SNS/SQS identifiers | Required staging replacements; no localhost or LocalStack defaults |
| POSTGRES_PASSWORD | Required secret input; no generated or example password is deployed automatically |
| KC_BOOTSTRAP_ADMIN_PASSWORD | Optional secret input for a later Keycloak deployment |
| AWS_ACCESS_KEY_ID / AWS_SECRET_ACCESS_KEY | Local emulator credentials omitted; use AWS workload roles |
| SNS_ENDPOINT_URL / SQS_ENDPOINT_URL | Omitted so SDKs use real regional AWS endpoints |
| LOCAL_USER_PASSWORD | Local test-user setup only; omitted |
| WORKER_REPLICAS / WORKER_CPUS / WORKER_MEMORY_LIMIT | Compose sizing omitted; configure future ECS tasks/services |
| TARGET_ALLOWED_ORIGINS | Defaults to `[]`, preserving deny-all scanning until configured |

`PGHOST` and `PGPORT` supplement the example for the runtime database connection.
The `ecs_secrets` output adds `PGDATABASE`, `PGUSER`, and `PGPASSWORD` aliases
referencing the same entries as `POSTGRES_DB`, `POSTGRES_USER`, and
`POSTGRES_PASSWORD`; no duplicate secret values are created. This matches
`app/db/session.py`, where Compose ordinarily supplies these aliases.
Do not also supply the alias names in input maps; validation rejects them.
The API receives only the allowlisted entries in `local.api_configuration_names`,
with database aliases renamed to match the application. Its `api_ecs_secrets`
output shows the exact injected names/ARNs. Keycloak administrator credentials,
SNS/SQS worker configuration, and scanner timing values are stored for future
workloads but are not injected into the API. Its execution role gets read access
only to its selected references. The API application role has no AWS permissions
by default because the current HTTP API persists jobs without publishing them.
Role permissions use managed policies and attachments. Deployment requires the
playground's managed-policy and attachment permissions; it no longer calls
`iam:PutRolePolicy` for these roles. Policies are intentionally untagged because
the playground denies `iam:TagPolicy`. Provider-wide default tags are omitted;
other resources keep their explicit module tags.

## Review and run

Requires Terraform 1.9+ and AWS provider 6.x. Authenticate through your AWS
profile/role; do not put AWS credentials in Terraform inputs. From this folder:

```sh
cp terraform.tfvars.example terraform.tfvars
# Edit terraform.tfvars: replace all service identifiers, URLs and passwords.
terraform init
terraform fmt -check
terraform validate
terraform plan
```

Review the plan, then use `terraform apply` when ready. The example contains
placeholders, not working staging service details. No backend is hardcoded:
Terraform defaults to local state until you configure a backend. Configure an
encrypted, access-controlled remote backend before using real secrets and
keep the same backend for all subsequent additions. Commit the root
`.terraform.lock.hcl` after initialization; real `.tfvars`, state, and plan files
are Git-ignored. Secret values are stored in Terraform state and saved plans.

The ALB, NAT gateway and stored configuration can incur charges even with an
empty ASG. An ALB with no healthy targets returns HTTP 503. The NAT's one-zone
availability tradeoff is documented in the network module.

## Push the first image and start the API

First apply with `api_desired_count = 0`. After ECR exists, run these commands
from the ElasticScan repository root using an AWS role/profile with ECR push
permissions (adjust the region when needed):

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

Update the Git-ignored `terraform.tfvars`:

```hcl
api_image_tag     = "release-001"
api_desired_count = 2
```

Or set `api_image_digest` to a reviewed `sha256:...` digest from this repository.
Then review/apply the new plan. Each replica needs a host because port 8000 is
fixed. Validation requires `asg_max_size` to allow one extra host for rolling
replacement when task count is nonzero; the default maximum of three permits
two replicas. The service explicitly selects the capacity provider and waits
for steady state. Image pushes and Terraform apply are not run automatically.

Before starting tasks, configure the real database and trusted OIDC endpoints,
run database migrations as a separate deployment job, and enable HTTPS on the
ALB with an ACM certificate. Stored endpoint strings do not make those services
available. Complete scan execution also needs separate dispatcher/worker services.

## Networking and operations

The ALB target group uses instance registration managed by the ASG. The API uses
fixed-port `bridge` networking and distinct-instance placement, with zone spread.
The service has no ECS `load_balancer` block, avoiding a second registration
owner. Host security groups permit the ALB on port 8000. Do not switch to `awsvpc`
or dynamic host ports without revisiting the target registration design.

ECS checks container `/health/live` for deployment health. ASG-owned ALB health
is not part of ECS deployment health, and task-only replacements do not have
fully coordinated ALB draining. Validate external routing and dependencies in
addition to ECS steady state. Read the ECS module README for this architecture's
limitations and runtime hardening. Application CloudWatch logs are disabled;
Container Insights is kept enabled to match the existing cluster:

```hcl
enable_cloudwatch_logging = false
enable_container_insights = true
```

Containers use local Docker `json-file` logs, rotated at 10 MiB with three files.
These logs remain on EC2 hosts and are lost when hosts are replaced; they are
not available in the ECS console's CloudWatch Logs view. Setting
enable_cloudwatch_logging to true enables application CloudWatch logging with
30-day retention and requires log-management permissions. Container Insights is
controlled separately and can still generate telemetry and charges. Changing
its current enabled setting requires `ecs:UpdateCluster`, which this lab denies;
keep enable_container_insights true to avoid requesting that update.
Review the plan if a previous apply already created the log group: disabling
logging schedules that Terraform-managed group for deletion and requires
`logs:DeleteLogGroup`. No AWS state changes are performed automatically here.

After changing injected values, use a new ECS deployment so tasks reload them.
From this folder, the existing release can be restarted with:

```sh
aws ecs update-service \
  --region us-east-1 \
  --cluster "$(terraform output -raw cluster_name)" \
  --service "$(terraform output -raw ecs_service_name)" \
  --force-new-deployment
```

Keep this root and state for subsequent changes; do not have a separate root
manage these same resources. The ECS module deliberately preserves ECR release
images, and a nonempty repository blocks deletion. Scale down/drain services
before removing capacity. Disable ALB deletion protection before teardown.
Secrets Manager uses the app-config module's default 30-day deletion recovery
window. Outputs include repository URL, service/cluster/provider names, role
ARNs, task-definition ARN, API references, and log-group name.

## Verification

After initialization, `terraform test` runs the included mocked integration
checks with dummy inputs and no AWS resources. Real deployment validation still
requires the pushed image, working dependencies, and an end-to-end API request.

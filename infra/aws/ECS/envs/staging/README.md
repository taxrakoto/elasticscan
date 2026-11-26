# Staging ECS infrastructure foundation

This root module composes `network`, `alb`, `asg`, and `app-config`. It creates
no ECS cluster, capacity provider, task definition, service, database, Keycloak
deployment, SNS topic, or SQS queue. Supply existing/planned dependency settings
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

The cluster name defaults to `fastapi-cluster` and is embedded in the requested
two-line user data. Create that cluster and its capacity provider later, before
scaling hosts. Scale-in protection is enabled for future managed termination
protection. The ASG module leaves subsequent desired-count management to ECS.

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
Do not also supply the alias names in input maps, to avoid duplicate ECS names.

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
coordinate that backend with future ECS additions. Commit the root
`.terraform.lock.hcl` after initialization; real `.tfvars`, state, and plan files
are Git-ignored. Secret values are stored in Terraform state and saved plans.

The ALB, NAT gateway and stored configuration can incur charges even with an
empty ASG. An ALB with no healthy targets returns HTTP 503. The NAT's one-zone
availability tradeoff is documented in the network module.

## Adding ECS later

Create the cluster using `cluster_name`, associate a capacity provider using
`autoscaling_group_arn`, and select that provider in the ECS service. Retain
managed draining and configure managed termination protection to match the ASG.

The ALB target group uses instance registration managed by the ASG. Expose the
API on fixed host port 8000 using `host` or fixed-port `bridge` networking, and
place tasks so registered hosts actually serve the application. Do not use
`awsvpc` or dynamic host ports with this ASG-managed target attachment, or add a
competing ECS registration owner for the same target group.

Use the ARN outputs and `ecs_secrets` references when defining task configuration.
Filter the references and read permissions to each workload's needs: the API
should not receive Keycloak administrator credentials. Attach injection read
permissions to the task execution role, not the host role. Values are loaded
when tasks start; changing stored values later requires a new ECS deployment.

Keep this root and state when adding ECS so you extend the existing foundation.
Do not have a separate root manage these same resources. Before teardown, disable
ALB deletion protection. Secrets Manager uses the app-config module's default
30-day deletion recovery window.

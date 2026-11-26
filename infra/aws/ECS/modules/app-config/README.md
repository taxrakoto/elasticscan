# Bulk application environment configuration

Manage `.env` entries as two Terraform maps:

- `parameters`: one SSM parameter per environment variable; `String` by default.
- `secrets`: one Secrets Manager secret and value version per environment variable.
- `secure_parameter_names`: optional subset of `parameters` stored as `SecureString`.

Resources are named `${path_prefix}/${ENV_NAME}`. Maps use stable variable names
as resource keys, so changing a value updates that entry and adding a key creates
a new resource. Variable names cannot appear in both maps. No EC2 user data or
ASG settings are modified. This module requires Terraform 1.9+ for cross-variable
input validation and uses the root environment's AWS provider.

## Bulk editing

In `infra/aws/ECS/envs/staging/main.tf`, declare root inputs and call the module:

```hcl
variable "parameters" {
  type      = map(string)
  sensitive = true
  default   = {}
}

variable "secrets" {
  type      = map(string)
  sensitive = true
  default   = {}
}

variable "secure_parameter_names" {
  type    = set(string)
  default = []
}

module "app_config" {
  source = "../../modules/app-config"

  path_prefix            = "/elasticscan/staging/api"
  parameters             = var.parameters
  secrets                = var.secrets
  secure_parameter_names = var.secure_parameter_names
  tags                   = { Project = "ElasticScan", Environment = "staging" }
}
```

Configure `required_version = ">= 1.9.0"`, the AWS provider, and a protected remote
state backend in the root environment. Copy `bulk.tfvars.example` to a local
`app-config.tfvars` file in that environment and replace the example values:

```hcl
parameters = {
  LOG_LEVEL        = "INFO"
  EXTERNAL_API_URL = "https://api.example.com"
}

secrets = {
  DATABASE_URL = "postgresql://app:replace-me@private-db.example.com:5432/elasticscan"
  API_KEY      = "replace-with-an-api-key"
}
```

Edit multiple entries in this file, then run from the root environment:

```sh
terraform init
terraform validate
terraform plan -var-file=app-config.tfvars
terraform apply -var-file=app-config.tfvars
```

`.tfvars` files are ignored by this repository; `.tfvars.example` files can be
committed. Keep all real values out of the examples. Both maps default to empty:
provide the same complete configuration on subsequent runs. Omitting previously
managed entries is a deletion, not an instruction to preserve them.

## Using existing .env content

Copy each `KEY=value` entry into the appropriate map, using strings. Send
ordinary configuration to `parameters`, credentials to `secrets`, and optionally
select SSM `SecureString` for encrypted parameters. Keep names identical to the
application's expected variable names.

This module manages individual entries, not an opaque `.env` file. It does not
parse dotenv syntax, execute shell substitutions, or expand `${OTHER_VARIABLE}`
references. Provide the final value that the application should receive. HCL
escapes differ from dotenv: use `\n` for a newline and `$${` for a literal `${`.
SSM values must be nonempty and Standard parameters are limited to 4 KiB; Secrets
Manager values must be nonempty and fit its 64 KiB limit. Do not copy Compose-only
hostnames, LocalStack endpoints, or dummy AWS credentials into production.

## ECS injection

Inside the ECS task definition's container JSON, use:

```hcl
container_definitions = jsonencode([{
  name      = "api"
  image     = "123456789012.dkr.ecr.eu-west-1.amazonaws.com/api:REPLACE_ME"
  essential = true
  secrets   = module.app_config.ecs_secrets
}])
```

Both SSM and Secrets Manager entries use the ECS `secrets` field so the task
definition contains ARNs instead of copied values. ECS sets normal environment
variables inside the container; the application does not need a mounted `.env`
file. This fragment does not include task CPU, memory, execution role, networking,
or port mappings. Keep the existing instance-target/fixed-host-port setup.

Attach the generated read policy to the ECS **task execution role**:

```hcl
resource "aws_iam_policy" "app_config_read" {
  name_prefix = "app-config-read-"
  policy = module.app_config.execution_role_policy_json
}

resource "aws_iam_role_policy_attachment" "app_config_read" {
  role       = aws_iam_role.task_execution.name
  policy_arn = aws_iam_policy.app_config_read.arn
}
```

This example assumes at least one configured entry and an execution role
defined by the caller. The policy output is null for empty maps; omit the policy
resource then. It supplements the execution role's existing image-pull/logging
permissions and does not attach permissions to the EC2 host role. Ensure the ECS
service waits for the read policy before launching tasks.

Optional `ssm_kms_key_arn` and `secrets_kms_key_arn` inputs select customer-managed
keys. The output policy includes `kms:Decrypt` for those keys when used; their key
policies must also allow the execution role. With no key inputs AWS uses its
service defaults. Private hosts need NAT or appropriate AWS service endpoints
to retrieve configuration.

Changing stored values does not update environment variables in running tasks.
Launch a new ECS deployment after applying changes, even if the task definition's
ARN references have not changed. This module does not force a deployment.

## State, edits, and deletion

Both maps are sensitive to hide values in normal Terraform output. **Values are
still stored in Terraform state and saved plans**, including SecureString and
Secrets Manager values. Use encrypted remote state with restricted access and
protect saved plans and backups. This module uses ordinary value arguments for
automatic updates when map values change; it does not use write-only arguments.
If secret values must never enter state, use an external value-population process
or a separate write-only interface with explicit update revisions.

Terraform owns these values. Edit the input maps rather than maintaining a
second source of truth in the AWS console; an apply can overwrite external edits.
Automatic secret rotation is not configured by this module.

Removing a parameter key deletes the SSM parameter. Removing a secret key
schedules its deletion with a 30-day recovery window by default (configurable
from 7 to 30 using `secret_recovery_window_in_days`). A scheduled-deletion secret
name cannot immediately be reused. Changing `path_prefix` changes resource
names, so review replacements before applying. Import existing resources before
managing them here; this module does not silently adopt existing parameters or
secrets.

## Outputs

- `parameter_arns`: environment name to SSM ARN.
- `secret_arns`: environment name to Secrets Manager ARN.
- `ecs_secrets`: combined, deterministically ordered ECS `name`/`valueFrom` list.
- `execution_role_policy_json`: resource-scoped injection permissions, or null.

Outputs contain references and permission metadata, not configuration values.
Secret reference outputs wait for initial value versions to be created.

## Verification

From this module directory, initialize Terraform and run `terraform test`.
The included tests use a mocked AWS provider and dummy values; they create no
AWS resources. They cover mixed storage, encrypted parameters, ECS references,
execution-role permissions, empty input, and invalid input rejection.

## References

- [ECS configuration and secrets](https://docs.aws.amazon.com/AmazonECS/latest/developerguide/specifying-sensitive-data.html)
- [Terraform SSM parameters](https://registry.terraform.io/providers/hashicorp/aws/latest/docs/resources/ssm_parameter)
- [Terraform secret versions](https://registry.terraform.io/providers/hashicorp/aws/latest/docs/resources/secretsmanager_secret_version)
- [Terraform sensitive data and state](https://developer.hashicorp.com/terraform/language/manage-sensitive-data)

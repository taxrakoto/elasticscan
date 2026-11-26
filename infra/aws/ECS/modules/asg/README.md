# ECS EC2 Auto Scaling Group

Creates an EC2 launch template, an Auto Scaling Group attached to existing
instance target groups, and an ECS host IAM role and instance profile.
The ECS cluster and capacity provider are configured by the caller.

The default AMI is AWS's recommended ECS-optimized Amazon Linux 2023 x86_64
image, retrieved from the public SSM parameter
`/aws/service/ecs/optimized-ami/amazon-linux-2023/recommended/image_id`.
The image includes the ECS agent; user data contains only:

```bash
#!/bin/bash
echo "ECS_CLUSTER=fastapi-cluster" >> /etc/ecs/ecs.config
```

`fastapi-cluster` is rendered from `cluster_name`. Cluster names are validated
before being inserted into the shell command. No application bootstrap,
migrations, secret retrieval, or package installation is added to user data.

## Usage

In `infra/aws/ECS/envs/staging/main.tf`, alongside the network and ALB calls
shown in their READMEs:

```hcl
resource "aws_ecs_cluster" "this" {
  name = "fastapi-cluster"
}

module "asg" {
  source = "../../modules/asg"

  name               = "elasticscan-staging"
  cluster_name       = aws_ecs_cluster.this.name
  private_subnet_ids = module.alb.private_subnet_ids
  security_group_ids = [module.alb.target_security_group_id]
  target_group_arns  = [module.alb.target_group_arn]
  instance_type     = "t3.small"

  min_size         = 0
  desired_capacity = 0
  max_size         = 3

  tags = { Project = "ElasticScan", Environment = "staging" }

  # Wait for the listener, target group, routing, and NAT before host creation.
  depends_on = [module.alb, module.network]
}

resource "aws_ecs_capacity_provider" "this" {
  name = "elasticscan-staging-ec2"

  auto_scaling_group_provider {
    auto_scaling_group_arn         = module.asg.autoscaling_group_arn
    managed_termination_protection = "ENABLED"
    managed_draining              = "ENABLED"

    managed_scaling {
      status                    = "ENABLED"
      target_capacity           = 100
      minimum_scaling_step_size = 1
      maximum_scaling_step_size = 2
    }
  }
}

resource "aws_ecs_cluster_capacity_providers" "this" {
  cluster_name       = aws_ecs_cluster.this.name
  capacity_providers = [aws_ecs_capacity_provider.this.name]

  default_capacity_provider_strategy {
    capacity_provider = aws_ecs_capacity_provider.this.name
    weight            = 1
  }
}
```

Configure the AWS provider and remote state in the root environment. Use
`terraform init`, `terraform validate`, and `terraform plan` there before
applying. This module does not deploy ECS application tasks.

## ALB and ECS networking

The input is named `target_group_arns`, matching the Terraform ASG argument
(not `target_groups_arns`). Every target group must use `target_type = "instance"`
and be compatible with the hosts' VPC, region, and account. The existing ALB
module creates this target type and supplies a security group for the hosts.

The ASG registers instances at the target group's fixed host port. For ECS,
use `host` networking or `bridge` networking with a fixed `hostPort` matching
`module.alb.target_port`. This attachment is incompatible with `awsvpc` tasks
and dynamic host ports. Do not also have ECS manage registrations in that same
target group. Configure task placement so registered hosts run the application;
launching a host and joining the cluster does not start an API task by itself.
Only one task using a given fixed host port can run on each host.

Place hosts in private subnets, disable automatic public IPv4 assignment, and
ensure the ALB covers the hosts' Availability Zones. NAT or the required VPC
endpoints must provide access to ECS, ECR, S3 image layers, and other required
AWS services. This module consumes subnet and security group IDs; it does not
create or verify their routing or rules.

ASG health checks deliberately use `EC2`: an ALB application health-check failure
does not cause the ASG to replace the host. This avoids treating an empty ECS
host or an application deployment failure as an EC2 failure. The ALB still
checks application health when routing requests.

## Capacity and host updates

- Defaults are minimum zero, initial desired zero, and maximum three. Create
  the empty ASG, associate its capacity provider with the cluster, and use that
  capacity provider in the ECS service strategy. For an existing service,
  explicitly select the provider; a default strategy does not migrate services.
- Terraform ignores changes to `desired_capacity` after ASG creation because
  ECS managed scaling owns it. Do not add competing ASG scaling policies.
- Scale-in protection defaults to true for ECS managed termination protection.
  The caller must configure that capacity provider, as above. If using this
  ASG without managed termination protection, set `protect_from_scale_in = false`
  and manage scaling separately; otherwise protected hosts cannot scale in
  normally. Clearing the ASG default does not clear protection on existing hosts.
- The launch template requires IMDSv2 and uses an encrypted 30 GiB gp3 root
  volume. Security groups are supplied by the caller. The host role has AWS's
  `AmazonEC2ContainerServiceforEC2Role` policy, without application-secret access.
- The SSM AMI lookup runs during Terraform refresh. A new recommended AMI can
  change the launch template at the next apply. Set `ami_id` to pin a reviewed
  ECS-optimized image. Use a matching instance architecture; ARM64 requires both
  an ARM64 AMI/parameter path and an ARM instance type.
- Updating the launch template affects new instances. Existing hosts are not
  automatically refreshed by this module. Coordinate host replacement with ECS
  managed draining and scale-in protection in a separate rollout.

## Parameter Store and Secrets Manager ownership

| Configuration | Owner |
| --- | --- |
| AWS public SSM AMI lookup | This ASG module reads it; AWS owns the parameter |
| Host bootstrap configuration | ASG/launch template; cluster name is a plain input |
| Application SSM parameters and secrets | Service configuration or a dedicated configuration/secrets module |
| RDS-managed credentials | Database module; pass the secret ARN to the consuming service |
| Secret ARN references and injection permissions | ECS service/task definition and task execution role |

For secrets injected through task-definition `secrets`, grant the task execution
role access to the referenced SSM parameters or Secrets Manager secrets, plus
KMS decrypt permissions where required. If application code fetches secrets at
runtime, those permissions belong to its task role. Keep the EC2 host role,
task execution role, and application task role separate. Secrets do not belong
in user data, AMIs, or plain task environment values. This module creates no
application parameters or secrets.

The Terraform identity needs `ssm:GetParameter` for the public AMI lookup unless
`ami_id` is supplied. This lookup runs during planning, not in the host user data.

## Inputs and outputs

Required: `name`, `cluster_name`, `private_subnet_ids`, `security_group_ids`,
and `target_group_arns`.

Optional: `instance_type` (`t3.small`), `ami_ssm_parameter` (AL2023 x86_64 public
parameter above), `ami_id` (null), `min_size` (0), `max_size` (3),
`desired_capacity` (0, initial only), `protect_from_scale_in` (true), `tags` ({}).

Outputs: `autoscaling_group_arn`, `autoscaling_group_name`, `launch_template_id`,
`launch_template_version`, `ami_id`, `instance_role_arn`, `instance_profile_name`.

## References

- [ECS-optimized AMI SSM lookup](https://docs.aws.amazon.com/AmazonECS/latest/developerguide/retrieve-ecs-optimized_AMI.html)
- [ECS container instance IAM role](https://docs.aws.amazon.com/AmazonECS/latest/developerguide/instance_IAM_role.html)
- [ASG capacity providers](https://docs.aws.amazon.com/AmazonECS/latest/developerguide/asg-capacity-providers.html)
- [ECS task execution role and secrets](https://docs.aws.amazon.com/AmazonECS/latest/developerguide/task_execution_IAM_role.html)

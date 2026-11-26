# Public ALB for private EC2 instance targets

Creates an internet-facing IPv4 Application Load Balancer, one configurable
HTTP or HTTPS listener, an instance target group, and two security groups:

| Security group | Inbound | Outbound |
| --- | --- | --- |
| ALB | TCP `listener_port` from `allowed_ipv4_cidrs` | TCP `target_port` to the EC2 host security group only |
| EC2 hosts | TCP `target_port` from the ALB security group only | All IPv4 destinations and protocols |

Security groups are stateful, so replies to allowed connections do not require
additional rules. Attaching other security groups to the hosts can expand access.

The ALB needs at least two public subnets, each in a different Availability Zone,
with internet-gateway routing. Supply subnets with sufficient free IP addresses
(AWS recommends at least a `/27` and eight free addresses per ALB subnet).
The module checks VPC membership and distinct public-subnet zones.

## Private targets and NAT routing

A target group belongs to a VPC, not to a subnet. This module uses
`target_type = "instance"`. Attach `target_group_arn` to an ASG so Auto Scaling
registers and deregisters EC2 instance IDs. The module itself does not create an
ASG, EC2 instances, ECS services, or static target attachments.

Place the ASG instances in `private_subnet_ids` and attach
`target_security_group_id` through the launch template. The module checks that
these subnets are in the same VPC, separate from ALB subnets, and do not
automatically assign public IPv4 addresses. It does not inspect route tables or
enforce placement of instances registered by an external caller. The ALB must
have a public subnet in every Availability Zone used by the target instances.

The network module supplies private `0.0.0.0/0 -> NAT gateway` routes and public
`0.0.0.0/0 -> IGW` routes. Host security-group egress permits internet destinations;
the route table sends that traffic through NAT. Security groups cannot be
attached to a NAT gateway, and the egress destination should not be the NAT
gateway's IP. The ALB talks directly to the hosts' primary private IPs, without
NAT. The broad host egress also permits VPC destinations; it is not destination
isolation for scanner workers.

## Usage

Root configuration in `infra/aws/ECS/envs/staging/main.tf`:

```hcl
terraform {
  required_version = ">= 1.5.0"

  required_providers {
    aws = {
      source  = "hashicorp/aws"
      version = "~> 6.0"
    }
  }
}

provider "aws" {
  region = "eu-west-1"
}

module "network" {
  source = "../../modules/network"

  name     = "elasticscan-staging"
  vpc_cidr = "10.0.0.0/16"

  public_subnets = {
    a = { cidr_block = "10.0.1.0/24", availability_zone = "eu-west-1a" }
    b = { cidr_block = "10.0.2.0/24", availability_zone = "eu-west-1b" }
  }

  private_subnets = {
    a = { cidr_block = "10.0.11.0/24", availability_zone = "eu-west-1a" }
    b = { cidr_block = "10.0.12.0/24", availability_zone = "eu-west-1b" }
  }

  nat_public_subnet_key = "a"
  tags                 = { Project = "ElasticScan", Environment = "staging" }
}

module "alb" {
  source = "../../modules/alb"

  name               = "elasticscan-staging"
  vpc_id             = module.network.vpc_id
  public_subnet_ids  = values(module.network.public_subnet_ids)
  private_subnet_ids = values(module.network.private_subnet_ids)

  listener_port      = 80
  listener_protocol  = "HTTP"
  allowed_ipv4_cidrs = ["0.0.0.0/0"]
  target_port        = 8000
  health_check_path  = "/health/live"

  tags = { Project = "ElasticScan", Environment = "staging" }

  # Wait for the complete network, including routes and NAT, before ALB creation.
  depends_on = [module.network]
}
```

For a public production endpoint, change the listener configuration to HTTPS
and supply an ACM certificate in the same region:

```hcl
# Inside module "alb":
listener_port     = 443
listener_protocol = "HTTPS"
certificate_arn   = "arn:aws:acm:eu-west-1:123456789012:certificate/REPLACE_ME"
```

This creates one listener; it does not automatically create an HTTP redirect.
The default HTTPS policy supports TLS 1.2 and TLS 1.3. Adjust `target_port` and
`target_protocol` to match the application listening on the EC2 host.

When defining the ASG, add these arguments inside `aws_autoscaling_group`:

```hcl
vpc_zone_identifier = module.alb.private_subnet_ids
target_group_arns   = [module.alb.target_group_arn]

# Ensure the target group is associated with the listener before ASG startup.
depends_on = [module.alb]
```

Inside the associated `aws_launch_template`, attach the target security group:

```hcl
vpc_security_group_ids = [module.alb.target_security_group_id]
```

These are resource fragments, not complete ASG or launch-template definitions.
Keep public IP assignment disabled on the instances. Auto Scaling registers each
instance at the target group's fixed `target_port` (8000 by default). Your
application must listen on that host port and pass the configured health check.
An empty target group is valid; until healthy instances are registered, the ALB
can return HTTP 503.

### ECS compatibility

An ECS cluster can still use this ASG through a capacity provider. For the
ASG-managed ALB attachment shown above, expose the application on each target
host using ECS `host` networking or `bridge` networking with a fixed `hostPort`
equal to `target_port`. For example, the relevant task-definition settings are:

```hcl
network_mode = "bridge"
container_definitions = jsonencode([{
  name      = "api"
  image     = "123456789012.dkr.ecr.eu-west-1.amazonaws.com/api:REPLACE_ME"
  essential = true
  portMappings = [{
    containerPort = 8000
    hostPort      = 8000 # Must match module.alb.target_port.
    protocol      = "tcp"
  }]
}])
```

With bridge networking, omit the ECS service `network_configuration` block;
subnets and security groups come from the EC2 hosts. A fixed host port allows
only one task using that port per host. ASG registration does not place an
application task on every instance: configure ECS placement and capacity so
registered hosts actually run the application. Hosts without it fail ALB health
checks. Account for task startup time when configuring health checks and ASG
replacement behavior.

This target group is incompatible with ECS `awsvpc` tasks, which require IP
targets. Dynamic host port mapping (`hostPort = 0`) also does not fit the
ASG-managed fixed-port registration shown here. For dynamic ports, ECS must
manage instance-and-port registrations and the security rules must permit the
chosen host-port range; do not have the ASG register targets in that same group.

### Existing deployments

Changing `target_type` from `ip` to `instance` replaces the target group.
Terraform creates a new group and updates the listener; existing task IP
registrations are not migrated. Review the plan and arrange healthy instance
targets before sending production traffic. The ALB itself can be retained.

## Inputs and outputs

Required inputs: `name`, `vpc_id`, `public_subnet_ids`, `private_subnet_ids`.

Optional inputs: `listener_port` (80), `listener_protocol` (HTTP),
`certificate_arn` (null; required for HTTPS), `allowed_ipv4_cidrs`
(`["0.0.0.0/0"]`), `target_port` (8000), `target_protocol` (HTTP),
`health_check_path` (`/health/live`), `enable_deletion_protection` (true),
and `tags` (empty map). Health checks use the target port and require HTTP 200.

Outputs: `alb_arn`, `alb_dns_name`, `alb_zone_id`, `listener_arn`,
`target_group_arn`, `alb_security_group_id`, `target_security_group_id`,
`private_subnet_ids`, and `target_port`.

Configure the AWS provider and state backend in the calling environment. Run
`terraform init`, `terraform validate`, and `terraform plan` there before
applying. ALB deletion protection is enabled by default; disable it explicitly
before destroying the ALB.

## AWS references

- [ALB security groups](https://docs.aws.amazon.com/elasticloadbalancing/latest/application/load-balancer-update-security-groups.html)
- [ASG target group attachment requirements](https://docs.aws.amazon.com/autoscaling/ec2/userguide/getting-started-elastic-load-balancing.html)
- [ECS ALB integration and port mapping](https://docs.aws.amazon.com/AmazonECS/latest/developerguide/alb.html)
- [NAT gateway basics](https://docs.aws.amazon.com/vpc/latest/userguide/nat-gateway-basics.html)
- [ALB subnets](https://docs.aws.amazon.com/elasticloadbalancing/latest/application/application-load-balancers.html#subnets-load-balancer)

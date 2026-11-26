# ECS network module

Creates one IPv4 VPC with DNS support, one internet gateway, named public and
private subnets, and two shared route tables:

- Public subnets: `0.0.0.0/0` through the internet gateway.
- Private subnets: `0.0.0.0/0` through one public NAT gateway with an Elastic IP.

At least one public subnet is required. Private subnets may be empty; the NAT
gateway and both route tables are always created. All subnet CIDRs must be
non-overlapping and contained within the VPC CIDR. Select Availability Zones
that exist in the root provider's region.

## Usage

Example root configuration in `infra/aws/ECS/envs/staging/main.tf`:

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

  tags = {
    Project     = "ElasticScan"
    Environment = "staging"
  }
}
```

The provider is configured by the caller. Subnet map keys provide stable resource
addresses when adding more subnets. Use `module.network.vpc_id`,
`module.network.public_subnet_ids`, and `module.network.private_subnet_ids` to
connect other modules. Subnet outputs are maps; use `values(...)` when a consumer
expects a list. Gateway IDs, route table IDs, and the NAT public IP are also
exported in `outputs.tf`.

## Operational behavior

- Public subnet instances do not automatically receive public IPv4 addresses.
  Resources requiring direct IPv4 internet access must explicitly receive a
  public address. The NAT gateway receives its own Elastic IP.
- The single NAT gateway resides in the selected public subnet and Availability
  Zone. Private subnets in other zones use it too, creating an availability
  dependency on that zone and potentially incurring cross-zone data charges.
  This intentionally implements a single NAT rather than a NAT per zone.
- NAT gateway and public IPv4 charges apply, including when private subnets are
  empty. Routing allows outbound connections; security groups and network ACLs
  must also permit the required traffic. Application security groups belong
  with the workloads that use this network.
- These routes provide general IPv4 internet access. Scanner destination
  restrictions must be enforced separately before deployment acceptance.
- This module does not run an apply or configure environment state. Run
  `terraform init`, `terraform validate`, and `terraform plan` from the calling
  environment, and review the plan before applying.

## References

- [VPC internet gateways](https://docs.aws.amazon.com/vpc/latest/userguide/VPC_Internet_Gateway.html)
- [Terraform NAT gateway resource](https://registry.terraform.io/providers/hashicorp/aws/latest/docs/resources/nat_gateway)

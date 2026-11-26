module "network" {
  source = "../../modules/network"

  name     = local.name
  vpc_cidr = var.vpc_cidr

  public_subnets = {
    a = { cidr_block = cidrsubnet(var.vpc_cidr, 8, 1), availability_zone = local.availability_zones[0] }
    b = { cidr_block = cidrsubnet(var.vpc_cidr, 8, 2), availability_zone = local.availability_zones[1] }
  }

  private_subnets = {
    a = { cidr_block = cidrsubnet(var.vpc_cidr, 8, 11), availability_zone = local.availability_zones[0] }
    b = { cidr_block = cidrsubnet(var.vpc_cidr, 8, 12), availability_zone = local.availability_zones[1] }
  }

  nat_public_subnet_key = "a"
  tags                  = local.tags
}

module "alb" {
  source = "../../modules/alb"

  name               = local.name
  vpc_id             = module.network.vpc_id
  public_subnet_ids  = values(module.network.public_subnet_ids)
  private_subnet_ids = values(module.network.private_subnet_ids)
  listener_port      = var.listener_port
  listener_protocol  = var.listener_protocol
  certificate_arn    = var.certificate_arn
  allowed_ipv4_cidrs = var.allowed_ipv4_cidrs
  target_port        = 8000
  health_check_path  = "/health/live"
  tags               = local.tags

  depends_on = [module.network]
}

module "asg" {
  source = "../../modules/asg"

  name               = local.name
  cluster_name       = var.cluster_name
  private_subnet_ids = module.alb.private_subnet_ids
  security_group_ids = [module.alb.target_security_group_id]
  target_group_arns  = [module.alb.target_group_arn]
  instance_type      = var.instance_type
  ami_id             = var.ami_id
  min_size           = 0
  desired_capacity   = 0
  max_size           = var.asg_max_size
  # ECS adds this management tag; track and propagate it so Terraform retains it.
  tags = merge(local.tags, { AmazonECSManaged = "true" })

  depends_on = [module.alb, module.network]
}

module "app_config" {
  source = "../../modules/app-config"

  path_prefix = "/elasticscan/staging"
  parameters  = merge(local.env_example_defaults, var.app_parameters)
  secrets     = var.app_secrets
  tags        = local.tags
}

module "ecs" {
  source = "../../modules/ecs"

  name                      = local.name
  cluster_name              = var.cluster_name
  autoscaling_group_arn     = module.asg.autoscaling_group_arn
  target_group_arn          = module.alb.target_group_arn
  container_port            = 8000
  image_tag                 = var.api_image_tag
  image_digest              = var.api_image_digest
  desired_count             = var.api_desired_count
  secrets                   = local.api_ecs_secrets
  enable_cloudwatch_logs    = var.enable_cloudwatch_logging
  enable_container_insights = var.enable_container_insights
  tags                      = local.tags
}

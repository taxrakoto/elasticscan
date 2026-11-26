data "aws_subnet" "public" {
  count = length(var.public_subnet_ids)
  id    = var.public_subnet_ids[count.index]
}

data "aws_subnet" "private" {
  count = length(var.private_subnet_ids)
  id    = var.private_subnet_ids[count.index]
}

resource "aws_lb" "this" {
  name                       = var.name
  internal                   = false
  load_balancer_type         = "application"
  ip_address_type            = "ipv4"
  subnets                    = var.public_subnet_ids
  security_groups            = [aws_security_group.alb.id]
  enable_deletion_protection = var.enable_deletion_protection
  drop_invalid_header_fields = true

  tags = merge(var.tags, { Name = var.name })

  lifecycle {
    precondition {
      condition     = alltrue([for subnet in data.aws_subnet.public : subnet.vpc_id == var.vpc_id])
      error_message = "All ALB public subnets must belong to vpc_id."
    }
    precondition {
      condition     = length(distinct([for subnet in data.aws_subnet.public : subnet.availability_zone])) == length(var.public_subnet_ids)
      error_message = "Each ALB public subnet must be in a different Availability Zone."
    }
    precondition {
      condition     = alltrue([for subnet in data.aws_subnet.private : subnet.vpc_id == var.vpc_id && !subnet.map_public_ip_on_launch])
      error_message = "All private target subnets must belong to vpc_id and disable automatic public IPv4 assignment."
    }
    precondition {
      condition     = length(setintersection(toset(var.public_subnet_ids), toset(var.private_subnet_ids))) == 0
      error_message = "Public ALB subnets and private target subnets must be separate."
    }
  }
}

resource "aws_lb_target_group" "this" {
  name_prefix = "ecs-"
  vpc_id      = var.vpc_id
  target_type = "instance"
  port        = var.target_port
  protocol    = var.target_protocol

  health_check {
    enabled  = true
    path     = var.health_check_path
    port     = "traffic-port"
    protocol = var.target_protocol
    matcher  = "200"
  }

  tags = merge(var.tags, { Name = "${var.name}-targets" })

  lifecycle {
    create_before_destroy = true
  }
}

resource "aws_lb_listener" "this" {
  load_balancer_arn = aws_lb.this.arn
  port              = var.listener_port
  protocol          = var.listener_protocol
  certificate_arn   = var.listener_protocol == "HTTPS" ? var.certificate_arn : null
  ssl_policy        = var.listener_protocol == "HTTPS" ? "ELBSecurityPolicy-TLS13-1-2-2021-06" : null

  default_action {
    type             = "forward"
    target_group_arn = aws_lb_target_group.this.arn
  }

  lifecycle {
    precondition {
      condition     = var.listener_protocol != "HTTPS" || try(length(trimspace(var.certificate_arn)) > 0, false)
      error_message = "An HTTPS listener requires certificate_arn."
    }
  }
}

resource "aws_security_group" "alb" {
  name_prefix = "${var.name}-alb-"
  description = "Public listener ingress and outbound connections to private targets"
  vpc_id      = var.vpc_id

  tags = merge(var.tags, { Name = "${var.name}-alb" })
}

resource "aws_security_group" "targets" {
  name_prefix = "${var.name}-targets-"
  description = "Inbound from the ALB only; outbound IPv4 access using private subnet NAT routing"
  vpc_id      = var.vpc_id

  tags = merge(var.tags, { Name = "${var.name}-targets" })
}

resource "aws_vpc_security_group_ingress_rule" "listener" {
  for_each = var.allowed_ipv4_cidrs

  security_group_id = aws_security_group.alb.id
  description       = "Client access to the ALB listener"
  cidr_ipv4         = each.value
  ip_protocol       = "tcp"
  from_port         = var.listener_port
  to_port           = var.listener_port
}

resource "aws_vpc_security_group_egress_rule" "alb_to_targets" {
  security_group_id            = aws_security_group.alb.id
  referenced_security_group_id = aws_security_group.targets.id
  description                  = "Application traffic and health checks to private EC2 hosts"
  ip_protocol                  = "tcp"
  from_port                    = var.target_port
  to_port                      = var.target_port
}

resource "aws_vpc_security_group_ingress_rule" "targets_from_alb" {
  security_group_id            = aws_security_group.targets.id
  referenced_security_group_id = aws_security_group.alb.id
  description                  = "Application traffic and health checks from the ALB only"
  ip_protocol                  = "tcp"
  from_port                    = var.target_port
  to_port                      = var.target_port
}

resource "aws_vpc_security_group_egress_rule" "targets_internet" {
  security_group_id = aws_security_group.targets.id
  description       = "Outbound IPv4 traffic; internet destinations use the private subnet NAT route"
  cidr_ipv4         = "0.0.0.0/0"
  ip_protocol       = "-1"
}

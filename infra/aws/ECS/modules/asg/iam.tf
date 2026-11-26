data "aws_partition" "current" {}

resource "aws_iam_role" "host" {
  name_prefix = "${var.name}-ecs-host-"
  assume_role_policy = jsonencode({
    Version = "2012-10-17"
    Statement = [{
      Effect    = "Allow"
      Action    = "sts:AssumeRole"
      Principal = { Service = "ec2.amazonaws.com" }
    }]
  })

  tags = merge(var.tags, { Name = "${var.name}-ecs-host" })
}

resource "aws_iam_role_policy_attachment" "ecs_host" {
  role       = aws_iam_role.host.name
  policy_arn = "arn:${data.aws_partition.current.partition}:iam::aws:policy/service-role/AmazonEC2ContainerServiceforEC2Role"
}

resource "aws_iam_instance_profile" "host" {
  name_prefix = "${var.name}-ecs-host-"
  role        = aws_iam_role.host.name

  tags = merge(var.tags, { Name = "${var.name}-ecs-host" })
}

resource "aws_eip" "nat" {
  domain = "vpc"

  tags = merge(var.tags, { Name = "${var.name}-nat-eip" })
}

resource "aws_nat_gateway" "this" {
  allocation_id     = aws_eip.nat.id
  connectivity_type = "public"
  subnet_id         = try(aws_subnet.public[var.nat_public_subnet_key].id, null)

  tags = merge(var.tags, { Name = "${var.name}-nat" })

  # Ensure the selected public subnet has its internet route before NAT startup.
  depends_on = [aws_route.public_internet, aws_route_table_association.public]

  lifecycle {
    precondition {
      condition     = contains(keys(var.public_subnets), var.nat_public_subnet_key)
      error_message = "nat_public_subnet_key must identify a subnet in public_subnets."
    }
  }
}

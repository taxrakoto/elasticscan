output "vpc_id" {
  description = "ID of the VPC."
  value       = aws_vpc.this.id
}

output "public_subnet_ids" {
  description = "Public subnet IDs keyed by the supplied subnet names."
  value       = { for key, subnet in aws_subnet.public : key => subnet.id }
}

output "private_subnet_ids" {
  description = "Private subnet IDs keyed by the supplied subnet names."
  value       = { for key, subnet in aws_subnet.private : key => subnet.id }
}

output "internet_gateway_id" {
  description = "ID of the internet gateway."
  value       = aws_internet_gateway.this.id
}

output "nat_gateway_id" {
  description = "ID of the single public NAT gateway."
  value       = aws_nat_gateway.this.id
}

output "nat_public_ip" {
  description = "Elastic IP used for private subnet outbound IPv4 traffic."
  value       = aws_eip.nat.public_ip
}

output "public_route_table_id" {
  description = "ID of the route table shared by public subnets."
  value       = aws_route_table.public.id
}

output "private_route_table_id" {
  description = "ID of the route table shared by private subnets."
  value       = aws_route_table.private.id
}

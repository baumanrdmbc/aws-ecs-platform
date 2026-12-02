data "aws_availability_zones" "available" {
  state = "available"
  filter {
    name   = "zone-type"
    values = ["availability-zone"]
  }
}
locals { zones = { for i, zone in slice(sort(data.aws_availability_zones.available.names), 0, 2) : tostring(i) => zone } }
resource "aws_vpc" "lab" {
  cidr_block           = "10.60.0.0/16"
  enable_dns_hostnames = true
  enable_dns_support   = true
  tags                 = { Name = "ecs-release-lab" }
}
resource "aws_internet_gateway" "lab" { vpc_id = aws_vpc.lab.id }
resource "aws_subnet" "edge" {
  for_each          = local.zones
  vpc_id            = aws_vpc.lab.id
  availability_zone = each.value
  cidr_block        = cidrsubnet(aws_vpc.lab.cidr_block, 8, 0 + tonumber(each.key))
  tags              = { Name = "edge-${each.value}" }
}
resource "aws_subnet" "tasks" {
  for_each          = local.zones
  vpc_id            = aws_vpc.lab.id
  availability_zone = each.value
  cidr_block        = cidrsubnet(aws_vpc.lab.cidr_block, 8, 10 + tonumber(each.key))
  tags              = { Name = "tasks-${each.value}" }
}
resource "aws_subnet" "database" {
  for_each          = local.zones
  vpc_id            = aws_vpc.lab.id
  availability_zone = each.value
  cidr_block        = cidrsubnet(aws_vpc.lab.cidr_block, 8, 20 + tonumber(each.key))
  tags              = { Name = "database-${each.value}" }
}
resource "aws_route_table" "edge" {
  vpc_id = aws_vpc.lab.id
  route {
    cidr_block = "0.0.0.0/0"
    gateway_id = aws_internet_gateway.lab.id
  }
}
resource "aws_route_table_association" "edge" {
  for_each       = aws_subnet.edge
  subnet_id      = each.value.id
  route_table_id = aws_route_table.edge.id
}
resource "aws_eip" "nat" {
  for_each = local.zones
  domain   = "vpc"
}
resource "aws_nat_gateway" "lab" {
  for_each      = local.zones
  allocation_id = aws_eip.nat[each.key].id
  subnet_id     = aws_subnet.edge[each.key].id
  depends_on    = [aws_internet_gateway.lab]
}
resource "aws_route_table" "tasks" {
  for_each = local.zones
  vpc_id   = aws_vpc.lab.id
  route {
    cidr_block     = "0.0.0.0/0"
    nat_gateway_id = aws_nat_gateway.lab[each.key].id
  }
}
resource "aws_route_table_association" "tasks" {
  for_each       = local.zones
  subnet_id      = aws_subnet.tasks[each.key].id
  route_table_id = aws_route_table.tasks[each.key].id
}
resource "aws_route_table" "database" { vpc_id = aws_vpc.lab.id }
resource "aws_route_table_association" "database" {
  for_each       = local.zones
  subnet_id      = aws_subnet.database[each.key].id
  route_table_id = aws_route_table.database.id
}
resource "aws_security_group" "edge" {
  name_prefix = "lab-edge-"
  vpc_id      = aws_vpc.lab.id
}
resource "aws_security_group" "tasks" {
  name_prefix = "lab-tasks-"
  vpc_id      = aws_vpc.lab.id
}
resource "aws_security_group" "database" {
  name_prefix = "lab-database-"
  vpc_id      = aws_vpc.lab.id
}
resource "aws_vpc_security_group_ingress_rule" "https" {
  security_group_id = aws_security_group.edge.id
  cidr_ipv4         = "0.0.0.0/0"
  ip_protocol       = "tcp"
  from_port         = 443
  to_port           = 443
}
resource "aws_vpc_security_group_egress_rule" "backend" {
  security_group_id            = aws_security_group.edge.id
  referenced_security_group_id = aws_security_group.tasks.id
  ip_protocol                  = "tcp"
  from_port                    = 8080
  to_port                      = 8080
}
resource "aws_vpc_security_group_ingress_rule" "app" {
  security_group_id            = aws_security_group.tasks.id
  referenced_security_group_id = aws_security_group.edge.id
  ip_protocol                  = "tcp"
  from_port                    = 8080
  to_port                      = 8080
}
resource "aws_vpc_security_group_egress_rule" "aws_api" {
  security_group_id = aws_security_group.tasks.id
  cidr_ipv4         = "0.0.0.0/0"
  ip_protocol       = "tcp"
  from_port         = 443
  to_port           = 443
}
resource "aws_vpc_security_group_egress_rule" "postgres" {
  security_group_id            = aws_security_group.tasks.id
  referenced_security_group_id = aws_security_group.database.id
  ip_protocol                  = "tcp"
  from_port                    = 5432
  to_port                      = 5432
}
resource "aws_vpc_security_group_ingress_rule" "client" {
  security_group_id            = aws_security_group.database.id
  referenced_security_group_id = aws_security_group.tasks.id
  ip_protocol                  = "tcp"
  from_port                    = 5432
  to_port                      = 5432
}
output "vpc" { value = aws_vpc.lab.id }
output "edge_subnets" { value = values(aws_subnet.edge)[*].id }
output "edge_sg" { value = aws_security_group.edge.id }
output "tasks_subnets" { value = values(aws_subnet.tasks)[*].id }
output "tasks_sg" { value = aws_security_group.tasks.id }
output "database_subnets" { value = values(aws_subnet.database)[*].id }
output "database_sg" { value = aws_security_group.database.id }

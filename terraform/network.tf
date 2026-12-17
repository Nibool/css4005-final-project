resource "aws_vpc" "main" {
  cidr_block           = var.vpc_cidr
  enable_dns_hostnames = true
  tags                 = { Name = "${local.p}-vpc" }
}

resource "aws_subnet" "s" {
  for_each          = local.subnets
  vpc_id            = aws_vpc.main.id
  cidr_block        = local.cidr[each.key]
  availability_zone = local.azs[each.value.az]
  tags              = { Name = "${local.p}-${each.key}" }
}

resource "aws_internet_gateway" "igw" {
  vpc_id = aws_vpc.main.id
  tags   = { Name = "${local.p}-igw" }
}

resource "aws_eip" "nat" {
  domain = "vpc"
  tags   = { Name = "${local.p}-nat" }
}

resource "aws_nat_gateway" "nat" {
  allocation_id = aws_eip.nat.id
  subnet_id     = aws_subnet.s["public-a"].id
  tags          = { Name = "${local.p}-nat" }
  depends_on    = [aws_internet_gateway.igw]
}

resource "aws_route_table" "public" {
  vpc_id = aws_vpc.main.id
  route {
    cidr_block = "0.0.0.0/0"
    gateway_id = aws_internet_gateway.igw.id
  }
  tags = { Name = "${local.p}-public" }
}

resource "aws_route_table" "private" {
  vpc_id = aws_vpc.main.id
  route {
    cidr_block     = "0.0.0.0/0"
    nat_gateway_id = aws_nat_gateway.nat.id
  }
  tags = { Name = "${local.p}-private" }
}

resource "aws_route_table_association" "a" {
  for_each       = local.subnets
  subnet_id      = aws_subnet.s[each.key].id
  route_table_id = startswith(each.key, "public") ? aws_route_table.public.id : aws_route_table.private.id
}

resource "aws_network_acl" "db" {
  vpc_id     = aws_vpc.main.id
  subnet_ids = [aws_subnet.s["db-a"].id, aws_subnet.s["db-b"].id]

  dynamic "ingress" {
    for_each = { 100 = "app-a", 110 = "app-b", 120 = "db-a", 130 = "db-b" }
    content {
      rule_no    = tonumber(ingress.key)
      action     = "allow"
      protocol   = "tcp"
      from_port  = 3306
      to_port    = 3306
      cidr_block = local.cidr[ingress.value]
    }
  }
  ingress {
    rule_no    = 140
    action     = "deny"
    protocol   = "tcp"
    from_port  = 3306
    to_port    = 3306
    cidr_block = "0.0.0.0/0"
  }
  # return traffic for connections that the DB servers open through NAT
  ingress {
    rule_no    = 200
    action     = "allow"
    protocol   = "tcp"
    from_port  = 1024
    to_port    = 65535
    cidr_block = "0.0.0.0/0"
  }
  ingress {
    rule_no    = 210
    action     = "allow"
    protocol   = "udp"
    from_port  = 1024
    to_port    = 65535
    cidr_block = "0.0.0.0/0"
  }
  egress {
    rule_no    = 100
    action     = "allow"
    protocol   = "-1"
    from_port  = 0
    to_port    = 0
    cidr_block = "0.0.0.0/0"
  }
  tags = { Name = "${local.p}-db-nacl" }
}

resource "aws_security_group" "g" {
  for_each = toset(["alb", "app", "db"])
  name     = "${local.p}-${each.key}"
  vpc_id   = aws_vpc.main.id
  egress {
    from_port   = 0
    to_port     = 0
    protocol    = "-1"
    cidr_blocks = ["0.0.0.0/0"]
  }
  tags = { Name = "${local.p}-${each.key}" }
}

resource "aws_vpc_security_group_ingress_rule" "alb" {
  for_each          = toset(["80", "443"])
  security_group_id = aws_security_group.g["alb"].id
  cidr_ipv4         = "0.0.0.0/0"
  ip_protocol       = "tcp"
  from_port         = tonumber(each.key)
  to_port           = tonumber(each.key)
}

resource "aws_vpc_security_group_ingress_rule" "app_from_alb" {
  security_group_id            = aws_security_group.g["app"].id
  referenced_security_group_id = aws_security_group.g["alb"].id
  ip_protocol                  = "tcp"
  from_port                    = 80
  to_port                      = 80
}

resource "aws_vpc_security_group_ingress_rule" "app_self" {
  security_group_id            = aws_security_group.g["app"].id
  referenced_security_group_id = aws_security_group.g["app"].id
  ip_protocol                  = "-1"
}

resource "aws_vpc_security_group_ingress_rule" "db" {
  for_each                     = toset(["app", "db"])
  security_group_id            = aws_security_group.g["db"].id
  referenced_security_group_id = aws_security_group.g[each.key].id
  ip_protocol                  = "tcp"
  from_port                    = 3306
  to_port                      = 3306
}

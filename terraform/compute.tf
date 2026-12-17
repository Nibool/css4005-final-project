locals {
  vms = {
    k3s-server  = { subnet = "app-a", type = "t3.medium", sg = "app", role = "server", ip = local.server_ip }
    k3s-agent-1 = { subnet = "app-b", type = "t3.small", sg = "app", role = "agent", ip = cidrhost(local.cidr["app-b"], 11) }
    k3s-agent-2 = { subnet = "app-a", type = "t3.small", sg = "app", role = "agent", ip = cidrhost(local.cidr["app-a"], 12) }
    db-primary  = { subnet = "db-a", type = "t3.small", sg = "db", role = "primary", ip = local.db_ip.primary }
    db-replica  = { subnet = "db-b", type = "t3.small", sg = "db", role = "replica", ip = local.db_ip.replica }
  }
  vars = {
    prefix     = local.p
    server_ip  = local.server_ip
    primary_ip = local.db_ip.primary
    bucket     = terraform_data.bucket.output
    repo_url   = var.repo_url
    ecr        = aws_ecr_repository.app.repository_url
    app_name   = var.app_name
    app_owner  = var.app_owner
  }
}

resource "aws_launch_template" "vm" {
  for_each      = local.vms
  name          = "${local.p}-${each.key}"
  image_id      = data.aws_ssm_parameter.ami.value
  instance_type = each.value.type
  user_data = base64encode(templatefile(
    "${path.module}/../scripts/${each.value.sg == "db" ? "db" : "node"}.sh.tftpl",
    merge(local.vars, { role = each.value.role, name = each.key })
  ))
  network_interfaces {
    device_index                = 0
    subnet_id                   = aws_subnet.s[each.value.subnet].id
    private_ip_address          = each.value.ip
    security_groups             = [aws_security_group.g[each.value.sg].id]
    associate_public_ip_address = false
    delete_on_termination       = true
  }

  iam_instance_profile { name = "LabInstanceProfile" }
  metadata_options {
    http_tokens                 = "required"
    http_put_response_hop_limit = 2
  }
  block_device_mappings {
    device_name = "/dev/sda1"
    ebs {
      volume_size = 20
      volume_type = "gp3"
      encrypted   = true
    }
  }
  dynamic "block_device_mappings" {
    for_each = each.value.sg == "db" ? [1] : []
    content {
      device_name = "/dev/sdf"
      ebs {
        volume_size = 10
        volume_type = "gp3"
        encrypted   = true
      }
    }
  }
  tag_specifications {
    resource_type = "volume"
    tags          = { Project = local.p, Name = "${local.p}-${each.key}" }
  }
}

resource "aws_instance" "vm" {
  for_each = local.vms
  launch_template {
    id      = aws_launch_template.vm[each.key].id
    version = aws_launch_template.vm[each.key].latest_version
  }
  tags       = { Name = "${local.p}-${each.key}" }
  depends_on = [aws_route_table_association.a, aws_ssm_parameter.s]
}

resource "tls_private_key" "alb" {
  algorithm = "RSA"
}

resource "tls_self_signed_cert" "alb" {
  private_key_pem = tls_private_key.alb.private_key_pem
  subject { common_name = "${local.p}.local" }
  validity_period_hours = 720
  allowed_uses          = ["server_auth", "digital_signature", "key_encipherment"]
}

resource "aws_acm_certificate" "alb" {
  private_key      = tls_private_key.alb.private_key_pem
  certificate_body = tls_self_signed_cert.alb.cert_pem
}

resource "aws_lb" "app" {
  name                       = "${local.p}-alb"
  load_balancer_type         = "application"
  security_groups            = [aws_security_group.g["alb"].id]
  subnets                    = [aws_subnet.s["public-a"].id, aws_subnet.s["public-b"].id]
  drop_invalid_header_fields = true
}

resource "aws_lb_target_group" "app" {
  name                 = "${local.p}-tg"
  port                 = 80
  protocol             = "HTTP"
  vpc_id               = aws_vpc.main.id
  deregistration_delay = 30
  health_check {
    path                = "/readyz"
    interval            = 10
    timeout             = 5
    healthy_threshold   = 2
    unhealthy_threshold = 3
  }
}

resource "aws_lb_target_group_attachment" "app" {
  for_each         = { for k, v in local.vms : k => v if v.sg == "app" }
  target_group_arn = aws_lb_target_group.app.arn
  target_id        = aws_instance.vm[each.key].id
}

resource "aws_lb_listener" "http" {
  load_balancer_arn = aws_lb.app.arn
  port              = 80
  protocol          = "HTTP"
  default_action {
    type = "redirect"
    redirect {
      port        = "443"
      protocol    = "HTTPS"
      status_code = "HTTP_301"
    }
  }
}

resource "aws_lb_listener" "https" {
  load_balancer_arn = aws_lb.app.arn
  port              = 443
  protocol          = "HTTPS"
  ssl_policy        = "ELBSecurityPolicy-TLS13-1-2-2021-06"
  certificate_arn   = aws_acm_certificate.alb.arn
  default_action {
    type             = "forward"
    target_group_arn = aws_lb_target_group.app.arn
  }
}

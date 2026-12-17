terraform {
  required_version = ">= 1.5"
  required_providers {
    aws    = { source = "hashicorp/aws", version = "~> 5.80" }
    random = { source = "hashicorp/random", version = "~> 3.6" }
    tls    = { source = "hashicorp/tls", version = "~> 4.0" }
  }
}

provider "aws" {
  region = "us-east-1"
  default_tags {
    tags = { Project = var.resource_prefix }
  }
}

variable "resource_prefix" { type = string }
variable "vpc_cidr" { type = string }
variable "app_name" { type = string }
variable "app_owner" { type = string }
variable "repo_url" { type = string }
variable "alert_email" { type = string }

data "aws_caller_identity" "me" {}
data "aws_availability_zones" "az" { state = "available" }
data "aws_ssm_parameter" "ami" {
  name = "/aws/service/canonical/ubuntu/server/24.04/stable/current/amd64/hvm/ebs-gp3/ami-id"
}

locals {
  p   = var.resource_prefix
  azs = slice(data.aws_availability_zones.az.names, 0, 2)
  subnets = {
    public-a = { net = 0, az = 0 }
    public-b = { net = 1, az = 1 }
    app-a    = { net = 10, az = 0 }
    app-b    = { net = 11, az = 1 }
    db-a     = { net = 20, az = 0 }
    db-b     = { net = 21, az = 1 }
  }
  bucket    = "${var.resource_prefix}-files-${data.aws_caller_identity.me.account_id}"
  cidr      = { for k, v in local.subnets : k => cidrsubnet(var.vpc_cidr, 8, v.net) }
  server_ip = cidrhost(local.cidr["app-a"], 10)
  db_ip = {
    primary = cidrhost(local.cidr["db-a"], 10)
    replica = cidrhost(local.cidr["db-b"], 10)
  }
}

output "url" { value = "https://${aws_lb.app.dns_name}" }
output "bucket" { value = terraform_data.bucket.output }
output "ecr" { value = aws_ecr_repository.app.repository_url }

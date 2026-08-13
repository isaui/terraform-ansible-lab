terraform {
  required_providers {
    aws = {
      version = "~> 6.0"
      source  = "hashicorp/aws"

    }
  }
}

provider "aws" {
  region = "us-east-1"
}

resource "aws_vpc" "webapp" {
  cidr_block           = "10.20.0.0/16"
  enable_dns_hostnames = true
  enable_dns_support   = true
  tags = {
    "Name" : "demo-webapp-vpc",
    "Environment" : "demo",
    "ManagedBy" : "Terraform"
  }
}

data "aws_availability_zones" "available" {
  state = "available"
}

resource "aws_subnet" "public_a" {
  vpc_id            = aws_vpc.webapp.id
  cidr_block        = "10.20.1.0/24"
  availability_zone = data.aws_availability_zones.available.names[0]
  tags = {
    "Name" : "demo-webapp-public-a",
    "Environment" : "demo",
    "ManagedBy" : "Terraform"
  }
}

resource "aws_subnet" "public_b" {
  vpc_id            = aws_vpc.webapp.id
  cidr_block        = "10.20.2.0/24"
  availability_zone = data.aws_availability_zones.available.names[1]
  tags = {
    "Name" : "demo-webapp-public-b",
    "Environment" : "demo",
    "ManagedBy" : "Terraform"
  }
}

resource "aws_internet_gateway" "webapp" {
  vpc_id = aws_vpc.webapp.id
  tags = {
    "Name"        = "demo-webapp-igw",
    "Environment" = "demo",
    "ManagedBy"   = "Terraform"
  }

}

resource "aws_route_table" "public" {
  vpc_id = aws_vpc.webapp.id
  tags = {
    "Name" : "demo-webapp-public",
    "Environment" : "demo",
    "ManagedBy" : "Terraform"
  }

}

resource "aws_route" "public_internet" {
  route_table_id         = aws_route_table.public.id
  destination_cidr_block = "0.0.0.0/0"
  gateway_id             = aws_internet_gateway.webapp.id
}

resource "aws_route_table_association" "public_a" {
  subnet_id      = aws_subnet.public_a.id
  route_table_id = aws_route_table.public.id
}

resource "aws_route_table_association" "public_b" {
  subnet_id      = aws_subnet.public_b.id
  route_table_id = aws_route_table.public.id
}

resource "aws_subnet" "app_a" {
  vpc_id            = aws_vpc.webapp.id
  cidr_block        = "10.20.11.0/24"
  availability_zone = data.aws_availability_zones.available.names[0]
  tags = {
    "Name" : "demo-webapp-app-a"
    "Environment" = "demo",
    "ManagedBy"   = "Terraform"
  }
  map_public_ip_on_launch = false

}

resource "aws_subnet" "app_b" {
  vpc_id            = aws_vpc.webapp.id
  cidr_block        = "10.20.12.0/24"
  availability_zone = data.aws_availability_zones.available.names[1]
  tags = {
    "Name" : "demo-webapp-app-b"
    "Environment" = "demo",
    "ManagedBy"   = "Terraform"
  }
  map_public_ip_on_launch = false
}
resource "aws_route_table" "app_private" {
  vpc_id = aws_vpc.webapp.id
  tags = {
    "Name" : "demo-webapp-app-private",
    "Environment" : "demo",
    "ManagedBy" : "Terraform"
  }
}

resource "aws_route_table_association" "app_a" {
  route_table_id = aws_route_table.app_private.id
  subnet_id      = aws_subnet.app_a.id
}

resource "aws_route_table_association" "app_b" {
  route_table_id = aws_route_table.app_private.id
  subnet_id      = aws_subnet.app_b.id
}

resource "aws_security_group" "alb" {
  name        = "demo-webapp-alb"
  description = "security group for ALB"
  vpc_id      = aws_vpc.webapp.id

  tags = {
    Name        = "demo-webapp-alb"
    Environment = "demo"
    ManagedBy   = "Terraform"
  }
}

resource "aws_security_group" "app" {
  name        = "demo-webapp-app"
  description = "security group for app"
  vpc_id      = aws_vpc.webapp.id

  tags = {
    Name        = "demo-webapp-app"
    Environment = "demo"
    ManagedBy   = "Terraform"
  }

  lifecycle {
    create_before_destroy = true
  }
}

resource "aws_vpc_security_group_ingress_rule" "alb_http" {
  security_group_id = aws_security_group.alb.id

  cidr_ipv4   = "0.0.0.0/0"
  ip_protocol = "tcp"
  from_port   = 80
  to_port     = 80

  description = "Allow public HTTP traffic to ALB"
}

resource "aws_vpc_security_group_egress_rule" "alb_to_app" {
  security_group_id            = aws_security_group.alb.id
  ip_protocol                  = "tcp"
  referenced_security_group_id = aws_security_group.app.id
  from_port                    = 80
  to_port                      = 80

  description = "Allow ALB to send HTTP traffic to application targets"
}

resource "aws_vpc_security_group_ingress_rule" "app_from_alb" {
  ip_protocol                  = "tcp"
  security_group_id            = aws_security_group.app.id
  referenced_security_group_id = aws_security_group.alb.id
  from_port                    = 80
  to_port                      = 80
  description                  = "Allow HTTP traffic from ALB to application targets"
}

data "aws_ami" "amazon_linux" {
  most_recent = true
  owners      = ["amazon"]

  filter {
    name   = "name"
    values = ["al2023-ami-2023.*-x86_64"]
  }

  filter {
    name   = "architecture"
    values = ["x86_64"]
  }

  filter {
    name   = "root-device-type"
    values = ["ebs"]
  }

  filter {
    name   = "virtualization-type"
    values = ["hvm"]
  }
}

resource "aws_instance" "app_a" {
  ami                         = data.aws_ami.amazon_linux.id
  instance_type               = "t3.micro"
  subnet_id                   = aws_subnet.app_a.id
  vpc_security_group_ids      = [aws_security_group.app.id]
  associate_public_ip_address = false
  user_data                   = file("${path.module}/user_data.sh")
  user_data_replace_on_change = true
  root_block_device {
    encrypted   = true
    volume_type = "gp3"
    volume_size = 8
  }
  metadata_options {
    http_endpoint = "enabled"
    http_tokens   = "required"
  }

  tags = {
    Name        = "demo-webapp-app-a"
    Environment = "demo"
    ManagedBy   = "Terraform"
  }
}

resource "aws_instance" "app_b" {
  ami                         = data.aws_ami.amazon_linux.id
  instance_type               = "t3.micro"
  subnet_id                   = aws_subnet.app_b.id
  vpc_security_group_ids      = [aws_security_group.app.id]
  associate_public_ip_address = false
  user_data                   = file("${path.module}/user_data.sh")
  user_data_replace_on_change = true

  root_block_device {
    encrypted   = true
    volume_type = "gp3"
    volume_size = 8
  }

  metadata_options {
    http_endpoint = "enabled"
    http_tokens   = "required"
  }

  tags = {
    Name        = "demo-webapp-app-b"
    Environment = "demo"
    ManagedBy   = "Terraform"
  }
}

resource "aws_lb_target_group" "webapp" {
  name                 = "demo-webapp-tg"
  port                 = 80
  protocol             = "HTTP"
  target_type          = "instance"
  vpc_id               = aws_vpc.webapp.id
  deregistration_delay = 30

  health_check {
    enabled             = true
    path                = "/"
    protocol            = "HTTP"
    matcher             = "200"
    interval            = 30
    healthy_threshold   = 2
    unhealthy_threshold = 2
    port                = "traffic-port"
    timeout             = 5
  }

  tags = {
    Name        = "demo-webapp-tg"
    Environment = "demo"
    ManagedBy   = "Terraform"
  }
}

resource "aws_lb_target_group_attachment" "app_a" {
  target_group_arn = aws_lb_target_group.webapp.arn
  target_id        = aws_instance.app_a.id
  port             = 80
}

resource "aws_lb_target_group_attachment" "app_b" {
  target_group_arn = aws_lb_target_group.webapp.arn
  target_id        = aws_instance.app_b.id
  port             = 80
}

resource "aws_lb" "webapp" {
  name                       = "demo-webapp-alb"
  internal                   = false
  load_balancer_type         = "application"
  security_groups            = [aws_security_group.alb.id]
  subnets                    = [aws_subnet.public_a.id, aws_subnet.public_b.id]
  enable_deletion_protection = false

  tags = {
    Name        = "demo-webapp-alb"
    Environment = "demo"
    ManagedBy   = "Terraform"
  }
}

resource "aws_lb_listener" "http" {
  protocol = "HTTP"
  load_balancer_arn = aws_lb.webapp.arn
  port = 80
  default_action {
    type = "forward"
    target_group_arn = aws_lb_target_group.webapp.arn
  }
}


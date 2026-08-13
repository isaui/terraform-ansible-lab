# Target akhir file ini:
# - membaca network yang akan dipakai untuk lab;
# - memilih AMI secara dinamis;
# - menyediakan akses SSH yang dibatasi ke IP operator;
# - membuat tepat dua EC2 dengan satu resource block;
# - membuka HTTP untuk verifikasi container.
#
# Tulis implementasinya sendiri. Gunakan PLAYBOOK.md sebagai urutan kerja.

locals {
  server_names = toset(["docker-a", "docker-b"])
}

data "aws_vpc" "default" {
  default = true
}

data "aws_subnets" "default" {
  filter {
    name   = "vpc-id"
    values = [data.aws_vpc.default.id]
  }
}

data "aws_ami" "ubuntu" {
  most_recent = true
  owners      = ["099720109477"]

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

  filter {
    name   = "name"
    values = ["ubuntu/images/hvm-ssd-gp3/ubuntu-noble-24.04-amd64-server-*"]
  }
}


resource "aws_key_pair" "ansible" {
  key_name   = "demo-terraform-ansible"
  public_key = file(var.ssh_public_key_path)

  tags = {
    Name        = "demo-terraform-ansible"
    Environment = "demo"
    ManagedBy   = "Terraform"
    Project     = "terraform-ansible"
  }
}

resource "aws_security_group" "docker_hosts" {
  name        = "demo-terraform-ansible"
  description = "Security group for Docker hosts lab"
  vpc_id      = data.aws_vpc.default.id

  tags = {
    Name        = "demo-terraform-ansible"
    Environment = "demo"
    ManagedBy   = "Terraform"
    Project     = "terraform-ansible"
  }
}

resource "aws_vpc_security_group_ingress_rule" "ssh" {
  security_group_id = aws_security_group.docker_hosts.id
  ip_protocol       = "tcp"
  from_port         = 22
  to_port           = 22
  cidr_ipv4         = var.ssh_allowed_cidr
  description       = "SSH from public IP operator"
}

resource "aws_vpc_security_group_ingress_rule" "http" {
  security_group_id = aws_security_group.docker_hosts.id
  ip_protocol       = "tcp"
  from_port         = 80
  to_port           = 80
  cidr_ipv4         = "0.0.0.0/0"
  description       = "Public HTTP for demo"
}

resource "aws_vpc_security_group_egress_rule" "all" {
  security_group_id = aws_security_group.docker_hosts.id
  ip_protocol       = "-1"
  cidr_ipv4         = "0.0.0.0/0"
  description       = "Outbound for packages and container images"
}

resource "aws_instance" "docker_host" {
  for_each = local.server_names

  ami                         = data.aws_ami.ubuntu.id
  instance_type               = var.instance_type
  subnet_id                   = sort(data.aws_subnets.default.ids)[0]
  associate_public_ip_address = true
  key_name                    = aws_key_pair.ansible.key_name
  vpc_security_group_ids      = [aws_security_group.docker_hosts.id]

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
    Name        = "demo-${each.key}"
    Environment = "demo"
    ManagedBy   = "Terraform"
    Project     = "terraform-ansible"
    Role        = "docker-host"
  }
}

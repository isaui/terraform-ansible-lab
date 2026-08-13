# Target akhir file ini:
# - membaca default VPC, subnet, dan Ubuntu 24.04 x86_64 AMI;
# - membuat satu k3s server t3.small dan dua agent t3.micro;
# - memasang semua node pada subnet dan Security Group yang sama;
# - membatasi SSH dan endpoint demo ke IP operator;
# - membuka trafik internal k3s hanya antarnode melalui self-reference SG;
# - menggunakan private IP untuk komunikasi cluster.
#
# Tulis implementasinya sendiri. Ikuti urutan pada PLAYBOOK.md.

locals {
  # TODO: buat map bernama k3s_nodes dengan key berikut:
  # k3s-server  -> role server, instance type dari var.server_instance_type
  # k3s-agent-1 -> role agent,  instance type dari var.agent_instance_type
  # k3s-agent-2 -> role agent,  instance type dari var.agent_instance_type
  k3s_nodes = {
    k3s-server = {
      role          = "server"
      instance_type = var.server_instance_type
    }

    k3s-agent-1 = {
      role          = "agent"
      instance_type = var.agent_instance_type
    }

    k3s-agent-2 = {
      role          = "agent"
      instance_type = var.agent_instance_type
    }
  }
}


# TODO: baca default VPC.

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
# TODO: baca seluruh subnet dalam default VPC.


# TODO: cari AMI resmi Canonical Ubuntu Server 24.04 Noble:
# - owner 099720109477;
# - architecture x86_64;
# - root device EBS;
# - virtualization HVM;
# - nama ubuntu/images/hvm-ssd-gp3/ubuntu-noble-24.04-amd64-server-*.

# TODO: daftarkan public SSH key sebagai aws_key_pair.k3s.

# TODO: buat aws_security_group.k3s_nodes pada default VPC.

resource "aws_key_pair" "key" {
  public_key = file(var.ssh_public_key_path)
}

resource "aws_security_group" "group" {
  vpc_id = data.aws_vpc.default.id
}

resource "aws_vpc_security_group_ingress_rule" "ssh" {
  security_group_id = aws_security_group.group.id
  ip_protocol       = "tcp"
  from_port         = 22
  to_port           = 22
  cidr_ipv4         = var.ssh_allowed_cidr
}

resource "aws_vpc_security_group_ingress_rule" "demo" {
  security_group_id = aws_security_group.group.id
  ip_protocol       = "tcp"
  from_port         = 30080
  to_port           = 30080
  cidr_ipv4         = var.ssh_allowed_cidr
}

resource "aws_vpc_security_group_ingress_rule" "k3s_api" {
  security_group_id            = aws_security_group.group.id
  ip_protocol                  = "tcp"
  from_port                    = 6443
  to_port                      = 6443
  referenced_security_group_id = aws_security_group.group.id
}

resource "aws_vpc_security_group_ingress_rule" "flannel" {
  security_group_id            = aws_security_group.group.id
  ip_protocol                  = "udp"
  from_port                    = 8472
  to_port                      = 8472
  referenced_security_group_id = aws_security_group.group.id
}

resource "aws_vpc_security_group_ingress_rule" "kubelet" {
  security_group_id            = aws_security_group.group.id
  ip_protocol                  = "tcp"
  from_port                    = 10250
  to_port                      = 10250
  referenced_security_group_id = aws_security_group.group.id
}

resource "aws_vpc_security_group_egress_rule" "all_ipv4" {
  security_group_id = aws_security_group.group.id

  ip_protocol = "-1"
  cidr_ipv4   = "0.0.0.0/0"

  description = "Allow outbound traffic for packages and container images"
}
# TODO: izinkan TCP 22 dari var.ssh_allowed_cidr.

# TODO: izinkan TCP 30080 dari var.ssh_allowed_cidr untuk NodePort demo.

# TODO: buat rule internal dengan referenced_security_group_id yang menunjuk
# kembali ke aws_security_group.k3s_nodes.id:
# - TCP 6443 untuk supervisor dan Kubernetes API;
# - UDP 8472 untuk Flannel VXLAN;
# - TCP 10250 untuk kubelet API dan metrics.
# Jangan pernah membuka UDP 8472 ke 0.0.0.0/0.

# TODO: izinkan seluruh egress IPv4 untuk package, binary, dan image pull.

resource "aws_instance" "k3s_node" {
  for_each = local.k3s_nodes

  ami                         = data.aws_ami.ubuntu.id
  instance_type               = each.value.instance_type
  subnet_id                   = sort(data.aws_subnets.default.ids)[0]
  associate_public_ip_address = true
  key_name                    = aws_key_pair.key.key_name
  vpc_security_group_ids      = [aws_security_group.group.id]

  root_block_device {
    encrypted             = true
    volume_type           = "gp3"
    volume_size           = var.root_volume_size
    delete_on_termination = true
  }

  metadata_options {
    http_endpoint = "enabled"
    http_tokens   = "required"
  }

  credit_specification {
    cpu_credits = "standard"
  }

  tags = {
    Name        = "demo-${each.key}"
    Environment = "demo"
    ManagedBy   = "Terraform"
    Project     = "terraform-k3s"
    Role        = each.value.role
  }
}
# TODO: buat ketiga EC2 melalui satu resource aws_instance.k3s_node dan for_each.
# Gunakan:
# - instance type dari nilai map setiap node;
# - subnet pertama dari daftar subnet yang sudah diurutkan;
# - public IP untuk SSH lab;
# - Security Group bersama;
# - gp3 terenkripsi dengan ukuran var.root_volume_size;
# - IMDSv2 wajib;
# - CPU credits standard agar tidak ada surplus-credit charge t3 unlimited;
# - tag Name, Environment, ManagedBy, Project, dan Role.

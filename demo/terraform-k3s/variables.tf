# TODO: deklarasikan input berikut beserta description dan type:
# - aws_region, default us-east-1;
# - server_instance_type, default t3.small;
# - agent_instance_type, default t3.micro;
# - root_volume_size, default 10 GiB;
# - ssh_allowed_cidr, wajib satu IPv4 /32;
# - ssh_public_key_path, default .local/ssh/terraform-k3s.pub.
#
# Tambahkan validation agar instance lab tetap memakai keluarga t3 yang sudah
# diverifikasi eligible pada account ini dan volume tidak lebih kecil dari 8 GiB.

variable "aws_region" {
  type    = string
  default = "us-east-1"
}

variable "server_instance_type" {
  type    = string
  default = "t3.small"
  validation {
    condition     = var.server_instance_type == "t3.small"
    error_message = "Server lab harus memakai t3.small."
  }
}

variable "agent_instance_type" {
  type    = string
  default = "t3.micro"
  validation {
    condition     = var.agent_instance_type == "t3.micro"
    error_message = "Agent lab harus memakai t3.micro."
  }
}

variable "root_volume_size" {
  type    = number
  default = 10
  validation {
    condition     = var.root_volume_size >= 8 && var.root_volume_size <= 10
    error_message = "Root volume lab harus antara 8 dan 10 GiB."
  }
}

variable "ssh_allowed_cidr" {
  type = string
  validation {
    condition     = can(cidrnetmask(var.ssh_allowed_cidr)) && endswith(var.ssh_allowed_cidr, "/32")
    error_message = "ssh_allowed_cidr harus berupa satu public IPv4 dengan prefix /32."
  }
}

variable "ssh_public_key_path" {
  description = "Relative path public key yang akan dipasang pada EC2."
  type        = string
  default     = ".local/ssh/terraform-k3s.pub"
}

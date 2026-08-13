variable "aws_region" {
  description = "AWS region untuk seluruh resource lab."
  type        = string
  default     = "us-east-1"
}

variable "instance_type" {
  description = "Tipe EC2 untuk kedua Docker host."
  type        = string
  default     = "t3.micro"
}

variable "ssh_allowed_cidr" {
  description = "Public IPv4 operator yang diizinkan mengakses SSH dalam format /32."
  type        = string

  validation {
    condition     = can(cidrnetmask(var.ssh_allowed_cidr)) && endswith(var.ssh_allowed_cidr, "/32")
    error_message = "ssh_allowed_cidr harus berupa satu public IPv4 dengan prefix /32."
  }
}

variable "ssh_public_key_path" {
  description = "Relative path public key yang akan dipasang pada EC2."
  type        = string
  default     = ".local/ssh/terraform-ansible.pub"
}

# TODO: tentukan versi minimum Terraform.
# TODO: deklarasikan provider hashicorp/aws versi mayor 6.
# TODO: konfigurasikan provider AWS menggunakan var.aws_region.

terraform {
  required_version = ">= 1.10.0"

  required_providers {
    aws = {
      source  = "hashicorp/aws"
      version = "~> 6.0"
    }
  }
}

provider "aws" {
  region = var.aws_region
}
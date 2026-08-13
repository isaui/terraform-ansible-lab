terraform {
  backend "s3" {
    bucket       = "terraform-state-420551259386-us-east-1"
    key          = "demo/terraform-k3s/terraform.tfstate"
    region       = "us-east-1"
    encrypt      = true
    use_lockfile = true
  }
}


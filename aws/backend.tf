terraform {
  backend "s3" {
    bucket       = "tfstate-123728378182-lab"
    key          = "lab-aws/terraform.tfstate"
    region       = "eu-west-1"
    encrypt      = true
    use_lockfile = true
  }
}

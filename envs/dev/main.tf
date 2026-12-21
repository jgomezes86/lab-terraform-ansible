terraform {
  required_version = ">= 1.10"
  required_providers {
    aws = {
      source  = "hashicorp/aws"
      version = "~> 6.0"
    }
  }

  backend "s3" {
    bucket       = "tfstate-123728378182-lab"
    key          = "envs/dev/terraform.tfstate"
    region       = "eu-west-1"
    encrypt      = true
    use_lockfile = true
  }
}

provider "aws" {
  region = "eu-west-1"

  default_tags {
    tags = {
      Proyecto   = "lab-terraform-ansible"
      Entorno    = "dev"
      Gestionado = "terraform"
    }
  }
}

module "web" {
  source = "../../modules/web-stack"

  name           = "dev"
  instance_count = 1
  app_version    = "v3"
}

output "alb_dns" {
  value = module.web.alb_dns
}

output "asg_name" {
  value = module.web.asg_name
}

terraform {
  required_version = ">= 1.5.0"

  required_providers {
    aws = {
      source  = "hashicorp/aws"
      version = "~> 5.0"
    }
    tls = {
      source  = "hashicorp/tls"
      version = "~> 4.0"
    }
  }

  backend "s3" {
    bucket  = "predml-terraform-state-ap-southeast-2"
    key     = "predml/learning-eks/terraform.tfstate"
    region  = "ap-southeast-2"
    encrypt = true
  }
}

provider "aws" {
  region = var.aws_region

  default_tags {
    tags = {
      Project   = var.project_name
      ManagedBy = "Terraform"
      Stack     = "learning-eks"
    }
  }
}

data "aws_caller_identity" "current" {}

data "terraform_remote_state" "predml" {
  backend = "s3"

  config = {
    bucket = var.state_bucket_name
    key    = var.existing_state_key
    region = var.aws_region
  }
}

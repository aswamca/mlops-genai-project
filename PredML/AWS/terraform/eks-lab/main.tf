data "aws_availability_zones" "available" {
  state = "available"
}

locals {
  private_cidrs = ["10.20.10.0/24", "10.20.11.0/24"]
  public_cidrs  = ["10.20.0.0/24", "10.20.1.0/24"]
  bucket_name   = data.terraform_remote_state.predml.outputs.s3_bucket_name
  bucket_arn    = data.terraform_remote_state.predml.outputs.s3_bucket_arn
  api_repo_uri  = data.terraform_remote_state.predml.outputs.ecr_api_uri
}

moved {
  from = module.eks
  to   = module.eks[0]
}

moved {
  from = module.iam_irsa
  to   = module.iam_irsa[0]
}

module "networking" {
  source = "../modules/learning-eks/networking"

  project_name         = var.project_name
  cluster_name         = var.cluster_name
  vpc_cidr             = "10.20.0.0/16"
  availability_zones   = slice(data.aws_availability_zones.available.names, 0, 2)
  public_subnet_cidrs  = local.public_cidrs
  private_subnet_cidrs = local.private_cidrs
  enable_nat_gateway   = var.enable_nat_gateway
}

module "iam_base" {
  source = "../modules/learning-eks/iam-base"

  project_name = var.project_name
}

module "eks" {
  count  = var.enable_eks_resources ? 1 : 0
  source = "../modules/learning-eks/eks"

  project_name             = var.project_name
  cluster_name             = var.cluster_name
  kubernetes_version       = var.kubernetes_version
  private_subnet_ids       = module.networking.private_subnet_ids
  cluster_role_arn         = module.iam_base.cluster_role_arn
  node_role_arn            = module.iam_base.node_role_arn
  console_access_role_name = var.console_access_role_name
  public_access_cidr       = var.public_access_cidr
  instance_types           = var.instance_types
  node_desired_size        = var.node_desired_size
  node_min_size            = var.node_min_size
  node_max_size            = var.node_max_size

  depends_on = [module.iam_base]
}

module "iam_irsa" {
  count  = var.enable_eks_resources ? 1 : 0
  source = "../modules/learning-eks/iam-irsa"

  project_name             = var.project_name
  oidc_issuer_url          = var.enable_eks_resources ? module.eks[0].oidc_issuer_url : ""
  oidc_provider_arn        = var.enable_eks_resources ? module.eks[0].oidc_provider_arn : ""
  aws_region               = var.aws_region
  account_id               = data.aws_caller_identity.current.account_id
  model_package_group_name = var.model_package_group_name
  data_bucket_arn          = local.bucket_arn
}

module "acm" {
  source = "../modules/learning-eks/acm"

  app_hostname = var.app_hostname
}

module "route53" {
  source = "../modules/learning-eks/route53"

  app_hostname                  = var.app_hostname
  route53_zone_id               = var.route53_zone_id
  certificate_domain_validation = module.acm.domain_validation_options
  alb_dns_name                  = var.alb_dns_name
  alb_zone_id                   = var.alb_zone_id
}

module "cognito" {
  source = "../modules/learning-eks/cognito"

  project_name          = var.project_name
  app_hostname          = var.app_hostname
  cognito_domain_prefix = var.cognito_domain_prefix
}

resource "aws_acm_certificate_validation" "app" {
  certificate_arn         = module.acm.certificate_arn
  validation_record_fqdns = module.route53.validation_record_fqdns
}

resource "aws_ecr_repository" "ui" {
  name                 = "${var.project_name}-ui"
  image_tag_mutability = "IMMUTABLE"
  force_delete         = true

  image_scanning_configuration {
    scan_on_push = true
  }
}

resource "aws_ecr_lifecycle_policy" "ui" {
  repository = aws_ecr_repository.ui.name

  policy = jsonencode({
    rules = [{
      rulePriority = 1
      description  = "Keep the latest five tagged UI builds"
      selection = {
        tagStatus     = "tagged"
        tagPrefixList = ["jenkins-"]
        countType     = "imageCountMoreThan"
        countNumber   = 5
      }
      action = { type = "expire" }
    }]
  })
}

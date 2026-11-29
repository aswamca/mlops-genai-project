output "cluster_name" {
  description = "Learning EKS cluster name."
  value       = try(module.eks[0].cluster_name, null)
}

output "cluster_endpoint" {
  description = "Kubernetes API endpoint."
  value       = try(module.eks[0].cluster_endpoint, null)
}

output "vpc_id" {
  description = "Learning VPC ID."
  value       = module.networking.vpc_id
}

output "public_subnet_ids" {
  description = "Public subnets used by the internet-facing ALB."
  value       = module.networking.public_subnet_ids
}

output "private_subnet_ids" {
  description = "Private EKS node subnets."
  value       = module.networking.private_subnet_ids
}

output "nat_gateway_id" {
  description = "Single zonal NAT Gateway ID."
  value       = module.networking.nat_gateway_id
}

output "api_image_repository_uri" {
  description = "Existing API ECR repository URI used by the deployment pipeline for eksapi-sha content-addressed images."
  value       = local.api_repo_uri
}

output "ui_image_repository_uri" {
  description = "Terraform-managed UI ECR repository URI."
  value       = aws_ecr_repository.ui.repository_url
}

output "api_pod_role_arn" {
  description = "IRSA role ARN used by the API pod for S3 and approved SageMaker Model Registry packages."
  value       = try(module.iam_irsa[0].api_role_arn, null)
}

output "load_balancer_controller_role_arn" {
  description = "IRSA role ARN for AWS Load Balancer Controller."
  value       = try(module.iam_irsa[0].load_balancer_controller_role_arn, null)
}

output "certificate_arn" {
  description = "DNS-validated ACM certificate ARN."
  value       = aws_acm_certificate_validation.app.certificate_arn
}

output "s3_bucket_name" {
  description = "Existing PredML data and artifact bucket."
  value       = local.bucket_name
}

output "model_package_group_name" {
  description = "SageMaker Model Registry group loaded by the API."
  value       = var.model_package_group_name
}

output "app_url" {
  description = "Application HTTPS URL."
  value       = "https://${var.app_hostname}"
}

output "cognito_user_pool_id" {
  description = "Cognito user pool ID used by the ALB authenticate action."
  value       = module.cognito.user_pool_id
}

output "cognito_user_pool_arn" {
  description = "Cognito user pool ARN used by the ALB authenticate action."
  value       = module.cognito.user_pool_arn
}

output "cognito_app_client_id" {
  description = "Cognito app client ID used by the ALB authenticate action."
  value       = module.cognito.app_client_id
}

output "cognito_domain" {
  description = "Cognito hosted-UI domain prefix."
  value       = module.cognito.domain
}

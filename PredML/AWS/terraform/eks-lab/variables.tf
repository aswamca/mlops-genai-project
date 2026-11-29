variable "aws_region" {
  description = "AWS region containing the existing PredML stack and learning EKS cluster."
  type        = string
  default     = "ap-southeast-2"
}

variable "project_name" {
  description = "Prefix used for resources in the separate EKS learning stack."
  type        = string
  default     = "predml-learning"
}

variable "state_bucket_name" {
  description = "Existing encrypted Terraform state bucket."
  type        = string
  default     = "predml-terraform-state-ap-southeast-2"
}

variable "existing_state_key" {
  description = "State key for the existing PredML SageMaker, S3, and ECR stack."
  type        = string
  default     = "predml/terraform.tfstate"
}

variable "model_package_group_name" {
  description = "SageMaker Model Registry group containing approved API models."
  type        = string
  default     = "predml-cost-forecaster"
}

variable "cluster_name" {
  description = "Name of the learning EKS cluster."
  type        = string
  default     = "predml-learning-eks"
}

variable "console_access_role_arn" {
  description = "IAM role used by the AWS console that receives read-only EKS Kubernetes access."
  type        = string
  default     = "arn:aws:iam::537751921146:role/AccountFullAccessRole"
}

variable "enable_eks_resources" {
  description = "Whether to manage the EKS cluster, node group, and IRSA resources."
  type        = bool
  default     = true
}

variable "enable_nat_gateway" {
  description = "Whether to manage the NAT Gateway and its Elastic IP."
  type        = bool
  default     = true
}

variable "kubernetes_version" {
  description = "Kubernetes version supported by EKS in the selected region."
  type        = string
  default     = "1.37"
}

variable "public_access_cidr" {
  description = "Single trusted public IPv4 CIDR permitted to access the ALB and EKS API, e.g. 203.0.113.10/32."
  type        = string

  validation {
    condition     = can(cidrnetmask(var.public_access_cidr)) && endswith(var.public_access_cidr, "/32")
    error_message = "public_access_cidr must be one IPv4 address with a /32 mask."
  }
}

variable "app_hostname" {
  description = "Public DNS hostname for the application, such as predml.example.com."
  type        = string
}

variable "route53_zone_id" {
  description = "ID of the existing public Route 53 hosted zone for app_hostname."
  type        = string
}

variable "cognito_domain_prefix" {
  description = "Globally unique Cognito hosted-UI domain prefix in this region."
  type        = string
}

variable "alb_dns_name" {
  description = "ALB DNS name, supplied by the Jenkins deployment stage after Ingress becomes ready."
  type        = string
  default     = ""
}

variable "alb_zone_id" {
  description = "Canonical hosted-zone ID for the ALB, supplied by Jenkins after Ingress becomes ready."
  type        = string
  default     = ""
}

variable "instance_types" {
  description = "EC2 instance types for the one-node learning managed node group. t3.small lowers cost but has limited memory for the API pod."
  type        = list(string)
  default     = ["t3.small"]
}

variable "node_desired_size" {
  description = "Desired managed node group size."
  type        = number
  default     = 1
}

variable "node_min_size" {
  description = "Minimum managed node group size."
  type        = number
  default     = 1
}

variable "node_max_size" {
  description = "Maximum managed node group size."
  type        = number
  default     = 1
}

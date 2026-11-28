variable "app_hostname" {
  type = string
}

variable "route53_zone_id" {
  type = string
}

variable "certificate_domain_validation" {
  type = list(object({
    domain_name           = string
    resource_record_name  = string
    resource_record_type  = string
    resource_record_value = string
  }))
}

variable "alb_dns_name" {
  type    = string
  default = ""
}

variable "alb_zone_id" {
  type    = string
  default = ""
}

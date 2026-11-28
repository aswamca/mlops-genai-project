resource "aws_route53_record" "certificate_validation" {
  for_each = {
    for option in var.certificate_domain_validation : option.domain_name => {
      name   = option.resource_record_name
      record = option.resource_record_value
      type   = option.resource_record_type
    }
  }

  zone_id         = var.route53_zone_id
  name            = each.value.name
  type            = each.value.type
  records         = [each.value.record]
  ttl             = 60
  allow_overwrite = true
}

resource "aws_route53_record" "app" {
  count = var.alb_dns_name == "" ? 0 : 1

  zone_id = var.route53_zone_id
  name    = var.app_hostname
  type    = "A"

  alias {
    name                   = var.alb_dns_name
    zone_id                = var.alb_zone_id
    evaluate_target_health = true
  }
}

output "validation_record_fqdns" {
  value = [for record in aws_route53_record.certificate_validation : record.fqdn]
}

data "aws_route53_zone" "selected" {
  count        = var.use_route53 ? 1 : 0
  name         = var.hosted_zone_name
  private_zone = var.public_load_balancer ? false : true
}

resource "aws_route53_record" "litellm" {
  count   = var.use_route53 ? 1 : 0
  zone_id = data.aws_route53_zone.selected[0].zone_id
  name    = var.record_name
  type    = "A"

  alias {
    name                   = data.aws_lb.ingress_alb.dns_name
    zone_id                = data.aws_lb.ingress_alb.zone_id
    evaluate_target_health = true
  }

  depends_on = [kubernetes_ingress_v1.litellm]
}

moved {
  from = aws_route53_record.litellm
  to   = aws_route53_record.litellm[0]
}

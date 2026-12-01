# Public ALB without CloudFront and no user-provided prefix list: create an empty list the user fills in,
# so a fresh deploy is closed by default on both ECS and EKS. CloudFront is only created on ECS.
locals {
  alb_behind_cloudfront  = var.use_cloudfront && var.deployment_platform == "ECS"
  create_alb_prefix_list = var.publicLoadBalancer && !local.alb_behind_cloudfront && var.alb_allowed_prefix_list_id == ""
}

resource "aws_ec2_managed_prefix_list" "alb_allowed" {
  count          = local.create_alb_prefix_list ? 1 : 0
  name           = "${var.name}-alb-allowed-ips"
  address_family = "IPv4"
  max_entries    = 30

  tags = {
    Name = "${var.name}-alb-allowed-ips"
  }

  # Entries are managed outside Terraform
  lifecycle {
    ignore_changes = [entry]
  }
}

output "AlbAllowedPrefixListId" {
  description = "Prefix list that may reach a public ALB not behind CloudFront; empty otherwise"
  value = (
    !var.publicLoadBalancer || local.alb_behind_cloudfront ? "" :
    var.alb_allowed_prefix_list_id != "" ? var.alb_allowed_prefix_list_id :
    aws_ec2_managed_prefix_list.alb_allowed[0].id
  )
}

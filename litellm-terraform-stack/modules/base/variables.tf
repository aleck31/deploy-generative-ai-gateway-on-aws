variable "name" {
  description = "Standard name to be used as prefix on all resources."
  type        = string
}

variable "vpc_id" {
  description = "ID of an existing VPC to use. If not provided, a new VPC will be created."
  type        = string
  default     = ""
}

variable "ecrLitellmRepository" {
  type        = string
  description = "Name of the LiteLLM ECR repository"
}

variable "ecrMiddlewareRepository" {
  type        = string
  description = "Name of the Middleware ECR repository"
}

variable "deployment_platform" {
  description = "Which platform to deploy (ECS or EKS)"
  type        = string
  
  validation {
    condition     = can(regex("^(ECS|EKS)$", upper(var.deployment_platform)))
    error_message = "DEPLOYMENT_PLATFORM must be either 'ECS' or 'EKS' (case insensitive)."
  }
}

variable "disable_outbound_network_access" {
    description = "Whether to disable outbound network access"
    type = bool
}

variable "create_vpc_endpoints_in_existing_vpc" {
  type    = bool
  description = "If using an existing VPC, set this to true to also create interface/gateway endpoints within it."
}

variable "hostedZoneName" {
  description = "Hosted zone name"
  type        = string
  default     = ""
}

variable "publicLoadBalancer" {
  description = "Whether the load balancer is public or private"
  type = bool
}

variable "use_cloudfront" {
  description = "Whether CloudFront fronts the ALB (ECS only)"
  type        = bool
}

variable "alb_allowed_prefix_list_id" {
  description = "User-provided prefix list allowed to reach a public ALB; empty = create one"
  type        = string
}

variable "create_private_hosted_zone_in_existing_vpc" {
  description = "In the case publicLoadBalancer=false (meaning we need a private hosted zone), and an vpc_id is provided, decides whether we create a private hosted zone, or assume one already exists and import it"
  type        = bool
}

variable "rds_instance_class" {
  type        = string
  description = "The instance class for the RDS database"
}

variable "rds_allocated_storage" {
  type        = number
  description = "The allocated storage in GB for the RDS database"
}

variable "rds_max_allocated_storage" {
  type        = number
  description = "Storage autoscaling ceiling in GB for the RDS database; 0 disables autoscaling"
}

variable "redis_node_type" {
  type        = string
  description = "The node type for Redis clusters"
}

variable "redis_num_cache_clusters" {
  type        = number
  description = "The number of cache clusters for Redis"
}

variable "use_route53" {
  description = "Whether to use Route53 for DNS management. If false, no Route53 resources will be created."
  type        = bool
  default     = false
}

variable "vpc_cidr_block" {
  description = "CIDR block for new VPC"
  type        = string
  default     = "10.31.0.0/16"
}

variable "enable_waf" {
  description = "Enable WAF Web ACL"
  type        = bool
  default     = false
}


variable "existing_litellm_master_key" {
  description = "Reuse an existing LITELLM_MASTER_KEY (empty = generate a new random one)"
  type        = string
  default     = ""
  sensitive   = true
}

variable "existing_litellm_salt_key" {
  description = "Reuse an existing LITELLM_SALT_KEY (empty = generate a new random one)"
  type        = string
  default     = ""
  sensitive   = true
}

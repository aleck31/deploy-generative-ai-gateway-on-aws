terraform {
  backend "s3" {}
  required_providers {
      helm = {
        source  = "hashicorp/helm"
        version = "~> 2.0"
      }
    }
}

data "aws_caller_identity" "current" {}
data "aws_region" "current" {}

locals {
  SolutionNameKeySatisfyingRestrictions = "Guidance-for-Running-Generative-AI-Gateway-Proxy-on-AWS"
  common_labels = {
    project     = "llmgateway"
    AWSSolution = "ToDo"
    GithubRepo  = "https://github.com/aws-solutions-library-samples/"
    SolutionID  = "SO9022"
    SolutionNameKey = "Guidance for Running Generative AI Gateway Proxy on AWS"
    SolutionVersionKey = "1.0.0"
  }
}


provider "aws" {
  default_tags {
    tags = local.common_labels
  }
}

resource "aws_servicecatalogappregistry_application" "solution_application" {
  # One AppRegistry application per account+region, so a second stack in the same
  # account/region needs its own name. Keep the historical name for the default stack.
  name = var.name == "litellm-stack" ? "${local.SolutionNameKeySatisfyingRestrictions}-${data.aws_region.current.name}-${data.aws_caller_identity.current.account_id}" : "${local.SolutionNameKeySatisfyingRestrictions}-${data.aws_region.current.name}-${data.aws_caller_identity.current.account_id}-${var.name}"
  description = "Service Catalog application to track and manage all your resources for the solution ${local.common_labels.SolutionNameKey}"

  tags = {
    "Solutions:SolutionID"      = local.common_labels.SolutionID
    "Solutions:SolutionName"    = local.common_labels.SolutionNameKey
    "Solutions:SolutionVersion" = local.common_labels.SolutionVersionKey
    "Solutions:ApplicationType" = "AWS-Solutions"
  }
}



locals {
  eks_cluster_name = local.platform == "EKS" ? module.eks_cluster[0].cluster_name : ""
  # exec gets a fresh token on each use; a static aws_eks_cluster_auth token expires
  # after 15 minutes and long applies/destroys then fail with Unauthorized.
  eks_exec = {
    api_version = "client.authentication.k8s.io/v1beta1"
    command     = "aws"
    args        = ["eks", "get-token", "--cluster-name", local.eks_cluster_name, "--region", data.aws_region.current.name]
  }
}

provider "kubernetes" {
  host                   = local.platform == "EKS" ? module.eks_cluster[0].cluster_endpoint : ""
  cluster_ca_certificate = local.platform == "EKS" ? base64decode(module.eks_cluster[0].cluster_ca) : ""
  exec {
    api_version = local.eks_exec.api_version
    command     = local.eks_exec.command
    args        = local.eks_exec.args
  }
}

provider "helm" {
  kubernetes {
    host                   = local.platform == "EKS" ? module.eks_cluster[0].cluster_endpoint : ""
    cluster_ca_certificate = local.platform == "EKS" ? base64decode(module.eks_cluster[0].cluster_ca) : ""
    exec {
      api_version = local.eks_exec.api_version
      command     = local.eks_exec.command
      args        = local.eks_exec.args
    }
  }
  # Isolated from the user's ~/.config/helm: a local repo with the same URL but no
  # cached index makes chart downloads fail with "no cached repo found".
  repository_config_path = "${path.root}/.helm/repositories.yaml"
  repository_cache       = "${path.root}/.helm/cache"
}

terraform {
  required_version = ">= 1.17.0, < 2.0.0"

  required_providers {
    kubernetes = {
      source  = "hashicorp/kubernetes"
      version = "~> 3.0"
    }
  }
}

locals {
  common_labels = {
    "app.kubernetes.io/managed-by" = "terraform"
    "app.kubernetes.io/part-of"    = "devhub"
    "devhub.io/resource-profile"   = var.resource_profile
  }
}

resource "kubernetes_resource_quota_v1" "this" {
  metadata {
    name      = "devhub-environment-quota"
    namespace = var.namespace
    labels    = local.common_labels
  }

  spec {
    hard = {
      "requests.cpu"    = var.cpu_request
      "requests.memory" = var.memory_request
      "limits.cpu"      = var.cpu_limit
      "limits.memory"   = var.memory_limit
      "pods"            = tostring(var.max_pods)
    }
  }
}

resource "kubernetes_limit_range_v1" "this" {
  metadata {
    name      = "devhub-container-limits"
    namespace = var.namespace
    labels    = local.common_labels
  }

  spec {
    limit {
      type = "Container"

      default         = var.limit_range_default
      default_request = var.limit_range_default_request
      min             = var.limit_range_min

      max = {
        cpu    = var.cpu_limit
        memory = var.memory_limit
      }
    }
  }
}

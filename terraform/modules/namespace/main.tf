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
  # Kubernetes labels disallow ':' and '/', so normalize Backstage entity refs
  # (e.g., group:default/backend-developers) while keeping the raw ref in annotations.
  sanitized_owner_label = trim(
    substr(
      replace(replace(var.owner, ":", "-"), "/", "-"),
      0,
      63,
    ),
    "-._",
  )
}

resource "kubernetes_namespace_v1" "this" {
  metadata {
    name = var.namespace

    labels = {
      "app.kubernetes.io/managed-by" = "terraform"
      "app.kubernetes.io/part-of"    = "devhub"
      "devhub.io/application"        = var.application
      "devhub.io/environment"        = var.environment
      "devhub.io/resource-profile"   = var.resource_profile
      "devhub.io/owner"              = local.sanitized_owner_label
    }

    annotations = {
      "devhub.io/owner"   = var.owner
      "devhub.io/managed" = "true"
    }
  }
}

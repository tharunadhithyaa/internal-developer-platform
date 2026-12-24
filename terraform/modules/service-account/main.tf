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
    "devhub.io/application"        = var.application
    "devhub.io/environment"        = var.environment
  }
}

resource "kubernetes_service_account_v1" "workload" {
  metadata {
    name      = var.service_account_name
    namespace = var.namespace
    labels    = local.common_labels
  }

  automount_service_account_token = var.automount_service_account_token
}

# Strictly namespace-scoped read-only Role (never cluster-admin or cross-namespace).
resource "kubernetes_role_v1" "workload" {
  metadata {
    name      = "devhub-workload-reader"
    namespace = var.namespace
    labels    = local.common_labels
  }

  rule {
    api_groups = [""]
    resources  = ["configmaps"]
    verbs      = ["get", "list", "watch"]
  }
}

resource "kubernetes_role_binding_v1" "workload" {
  metadata {
    name      = "devhub-workload-binding"
    namespace = var.namespace
    labels    = local.common_labels
  }

  role_ref {
    api_group = "rbac.authorization.k8s.io"
    kind      = "Role"
    name      = kubernetes_role_v1.workload.metadata[0].name
  }

  subject {
    kind      = "ServiceAccount"
    name      = kubernetes_service_account_v1.workload.metadata[0].name
    namespace = var.namespace
  }
}

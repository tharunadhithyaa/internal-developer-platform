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

# Default-deny all ingress and egress inside the isolated namespace.
resource "kubernetes_network_policy_v1" "default_deny" {
  metadata {
    name      = "devhub-default-deny"
    namespace = var.namespace
    labels    = local.common_labels
  }

  spec {
    pod_selector {}
    policy_types = ["Ingress", "Egress"]
  }
}

# Permit intra-namespace pod communication without exposing other tenants (e.g. civicpulse).
resource "kubernetes_network_policy_v1" "allow_same_namespace" {
  metadata {
    name      = "devhub-allow-same-namespace"
    namespace = var.namespace
    labels    = local.common_labels
  }

  spec {
    pod_selector {}
    policy_types = ["Ingress", "Egress"]

    ingress {
      from {
        pod_selector {}
      }
    }

    egress {
      to {
        pod_selector {}
      }
    }
  }
}

# Permit DNS lookups to kube-system CoreDNS only.
resource "kubernetes_network_policy_v1" "allow_dns_egress" {
  metadata {
    name      = "devhub-allow-dns-egress"
    namespace = var.namespace
    labels    = local.common_labels
  }

  spec {
    pod_selector {}
    policy_types = ["Egress"]

    egress {
      to {
        namespace_selector {
          match_labels = {
            "kubernetes.io/metadata.name" = "kube-system"
          }
        }
      }

      ports {
        port     = "53"
        protocol = "UDP"
      }

      ports {
        port     = "53"
        protocol = "TCP"
      }
    }
  }
}

# Permit Prometheus scraping from the shared monitoring namespace on the metrics port.
resource "kubernetes_network_policy_v1" "allow_monitoring_scrape" {
  metadata {
    name      = "devhub-allow-monitoring-scrape"
    namespace = var.namespace
    labels    = local.common_labels
  }

  spec {
    pod_selector {}
    policy_types = ["Ingress"]

    ingress {
      from {
        namespace_selector {
          match_labels = {
            "kubernetes.io/metadata.name" = "monitoring"
          }
        }
      }

      ports {
        port     = tostring(var.metrics_port)
        protocol = "TCP"
      }
    }
  }
}

locals {
  reserved_names = toset([
    "default",
    "kube-system",
    "kube-public",
    "kube-node-lease",
    "argocd",
    "monitoring",
    "civicpulse",
    "devhub",
    "traefik",
    "postgres",
  ])
}

variable "namespace" {
  type        = string
  description = "Target isolated namespace where baseline NetworkPolicies are applied."

  validation {
    condition     = can(regex("^[a-z][a-z0-9-]{1,61}[a-z0-9]$", var.namespace))
    error_message = "namespace must be a valid lowercase DNS-1123 label (3-63 chars)."
  }

  validation {
    condition     = !contains(local.reserved_names, var.namespace) && !startswith(var.namespace, "civicpulse")
    error_message = "namespace is reserved or protected and cannot be managed by DevHub."
  }
}

variable "application" {
  type        = string
  description = "Validated DevHub application name (3-30 lowercase alphanumeric/hyphen chars)."

  validation {
    condition     = can(regex("^[a-z][a-z0-9-]{1,28}[a-z0-9]$", var.application))
    error_message = "application must be 3-30 lowercase alphanumeric/hyphen characters starting and ending alphanumeric."
  }

  validation {
    condition     = !contains(local.reserved_names, var.application)
    error_message = "application name is reserved and cannot be managed by DevHub."
  }
}

variable "environment" {
  type        = string
  description = "Allowed sandbox environment tier (development or testing only)."

  validation {
    condition     = contains(["development", "testing"], var.environment)
    error_message = "environment must be 'development' or 'testing'."
  }
}

variable "metrics_port" {
  type        = number
  description = "Application HTTP metrics port allowed from the shared monitoring namespace."
  default     = 8080

  validation {
    condition     = var.metrics_port >= 1024 && var.metrics_port <= 65535 && floor(var.metrics_port) == var.metrics_port
    error_message = "metrics_port must be an integer between 1024 and 65535."
  }
}

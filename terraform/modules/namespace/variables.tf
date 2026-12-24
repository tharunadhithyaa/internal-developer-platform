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
  description = "Target Kubernetes namespace name (<application>-dev or <application>-testing)."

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

variable "resource_profile" {
  type        = string
  description = "Approved quota profile tier (small, medium, or large)."

  validation {
    condition     = contains(["small", "medium", "large"], var.resource_profile)
    error_message = "resource_profile must be 'small', 'medium', or 'large'."
  }
}

variable "owner" {
  type        = string
  description = "Backstage entity reference owning this environment (group:<ns>/<name> or user:<ns>/<name>)."

  validation {
    condition     = can(regex("^(group|user):[a-z0-9-]+/[a-z0-9][a-z0-9._-]*$", var.owner))
    error_message = "owner must match 'group:<namespace>/<name>' or 'user:<namespace>/<name>'."
  }
}

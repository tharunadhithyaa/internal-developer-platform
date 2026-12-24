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
  description = "Target isolated namespace where the workload ServiceAccount and scoped Role are created."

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

variable "service_account_name" {
  type        = string
  description = "Name of the least-privilege workload ServiceAccount created inside the environment namespace."
  default     = "devhub-workload"

  validation {
    condition     = can(regex("^[a-z][a-z0-9-]{1,61}[a-z0-9]$", var.service_account_name))
    error_message = "service_account_name must be a valid lowercase DNS-1123 label (3-63 chars)."
  }
}

variable "automount_service_account_token" {
  type        = bool
  description = "Controls automatic mounting of Kubernetes API tokens into pods using this ServiceAccount."
  default     = false
}

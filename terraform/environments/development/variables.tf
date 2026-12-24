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
  description = "Fixed environment tier for this root configuration (development)."
  default     = "development"

  validation {
    condition     = var.environment == "development"
    error_message = "environments/development allows only environment = 'development'."
  }
}

variable "namespace" {
  type        = string
  description = "Isolated development namespace matching <application>-dev."

  validation {
    condition     = can(regex("^[a-z][a-z0-9-]{1,61}[a-z0-9]$", var.namespace))
    error_message = "namespace must be a valid lowercase DNS-1123 label (3-63 chars)."
  }

  validation {
    condition     = !contains(local.reserved_names, var.namespace) && !startswith(var.namespace, "civicpulse")
    error_message = "namespace is reserved or protected and cannot be managed by DevHub."
  }

  validation {
    condition     = var.namespace == "${var.application}-dev"
    error_message = "development namespace must equal '<application>-dev'."
  }
}

variable "owner" {
  type        = string
  description = "Backstage entity reference owning this environment."

  validation {
    condition     = can(regex("^(group|user):[a-z0-9-]+/[a-z0-9][a-z0-9._-]*$", var.owner))
    error_message = "owner must match 'group:<namespace>/<name>' or 'user:<namespace>/<name>'."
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

variable "cpu_request" {
  type        = string
  description = "Hard namespace CPU request quota (e.g., 100m, 250m, 500m)."

  validation {
    condition     = can(regex("^[0-9]+m$|^[0-9]+(\\.[0-9]+)?$", var.cpu_request))
    error_message = "cpu_request must be a valid Kubernetes CPU quantity."
  }
}

variable "memory_request" {
  type        = string
  description = "Hard namespace memory request quota (e.g., 128Mi, 256Mi, 512Mi)."

  validation {
    condition     = can(regex("^[0-9]+(Mi|Gi|M|G)$", var.memory_request))
    error_message = "memory_request must be a valid Kubernetes memory quantity."
  }
}

variable "cpu_limit" {
  type        = string
  description = "Hard namespace CPU limit quota and per-container max bound."

  validation {
    condition     = can(regex("^[0-9]+m$|^[0-9]+(\\.[0-9]+)?$", var.cpu_limit))
    error_message = "cpu_limit must be a valid Kubernetes CPU quantity."
  }
}

variable "memory_limit" {
  type        = string
  description = "Hard namespace memory limit quota and per-container max bound."

  validation {
    condition     = can(regex("^[0-9]+(Mi|Gi|M|G)$", var.memory_limit))
    error_message = "memory_limit must be a valid Kubernetes memory quantity."
  }
}

variable "max_pods" {
  type        = number
  description = "Maximum Pods permitted inside the isolated namespace."

  validation {
    condition     = var.max_pods >= 1 && var.max_pods <= 20 && floor(var.max_pods) == var.max_pods
    error_message = "max_pods must be an integer between 1 and 20."
  }
}

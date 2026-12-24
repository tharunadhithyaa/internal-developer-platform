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
  description = "Target isolated namespace where ResourceQuota and LimitRange are created."

  validation {
    condition     = can(regex("^[a-z][a-z0-9-]{1,61}[a-z0-9]$", var.namespace))
    error_message = "namespace must be a valid lowercase DNS-1123 label (3-63 chars)."
  }

  validation {
    condition     = !contains(local.reserved_names, var.namespace) && !startswith(var.namespace, "civicpulse")
    error_message = "namespace is reserved or protected and cannot be managed by DevHub."
  }
}

variable "resource_profile" {
  type        = string
  description = "Approved DevHub resource profile (small, medium, or large)."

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
    error_message = "cpu_request must be a valid Kubernetes CPU quantity (e.g., 100m)."
  }
}

variable "memory_request" {
  type        = string
  description = "Hard namespace memory request quota (e.g., 128Mi, 256Mi, 512Mi)."

  validation {
    condition     = can(regex("^[0-9]+(Mi|Gi|M|G)$", var.memory_request))
    error_message = "memory_request must be a valid Kubernetes memory quantity (e.g., 128Mi)."
  }
}

variable "cpu_limit" {
  type        = string
  description = "Hard namespace CPU limit quota and per-container LimitRange ceiling."

  validation {
    condition     = can(regex("^[0-9]+m$|^[0-9]+(\\.[0-9]+)?$", var.cpu_limit))
    error_message = "cpu_limit must be a valid Kubernetes CPU quantity (e.g., 250m)."
  }
}

variable "memory_limit" {
  type        = string
  description = "Hard namespace memory limit quota and per-container LimitRange ceiling."

  validation {
    condition     = can(regex("^[0-9]+(Mi|Gi|M|G)$", var.memory_limit))
    error_message = "memory_limit must be a valid Kubernetes memory quantity (e.g., 256Mi)."
  }
}

variable "max_pods" {
  type        = number
  description = "Maximum number of Pods allowed inside the isolated namespace."

  validation {
    condition     = var.max_pods >= 1 && var.max_pods <= 20 && floor(var.max_pods) == var.max_pods
    error_message = "max_pods must be an integer between 1 and 20."
  }
}

variable "limit_range_default_request" {
  type = object({
    cpu    = string
    memory = string
  })
  description = "Default per-container CPU and memory requests when omitted by pod specs."
  default = {
    cpu    = "50m"
    memory = "64Mi"
  }
}

variable "limit_range_default" {
  type = object({
    cpu    = string
    memory = string
  })
  description = "Default per-container CPU and memory limits when omitted by pod specs."
  default = {
    cpu    = "150m"
    memory = "128Mi"
  }
}

variable "limit_range_min" {
  type = object({
    cpu    = string
    memory = string
  })
  description = "Minimum per-container CPU and memory bounds."
  default = {
    cpu    = "25m"
    memory = "32Mi"
  }
}

terraform {
  required_version = ">= 1.17.0, < 2.0.0"

  backend "local" {}

  required_providers {
    kubernetes = {
      source  = "hashicorp/kubernetes"
      version = "~> 3.0"
    }
  }
}

# Reads KUBECONFIG (e.g. scoped DevHub kubeconfig inside Docker) automatically.
provider "kubernetes" {}

module "namespace" {
  source = "../../modules/namespace"

  namespace        = var.namespace
  application      = var.application
  environment      = var.environment
  resource_profile = var.resource_profile
  owner            = var.owner
}

module "resource_quota" {
  source = "../../modules/resource-quota"

  namespace        = module.namespace.name
  resource_profile = var.resource_profile
  cpu_request      = var.cpu_request
  memory_request   = var.memory_request
  cpu_limit        = var.cpu_limit
  memory_limit     = var.memory_limit
  max_pods         = var.max_pods
}

module "service_account" {
  source = "../../modules/service-account"

  namespace   = module.namespace.name
  application = var.application
  environment = var.environment
}

module "network_policy" {
  source = "../../modules/network-policy"

  namespace   = module.namespace.name
  application = var.application
  environment = var.environment
}

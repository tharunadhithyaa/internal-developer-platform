mock_provider "kubernetes" {}

variables {
  application      = "orders-api"
  environment      = "development"
  namespace        = "orders-api-dev"
  owner            = "group:default/backend-developers"
  resource_profile = "small"
  cpu_request      = "100m"
  memory_request   = "128Mi"
  cpu_limit        = "250m"
  memory_limit     = "256Mi"
  max_pods         = 4
}

run "valid_small_development_plan" {
  command = plan

  assert {
    condition     = output.namespace == "orders-api-dev"
    error_message = "Expected namespace output to match orders-api-dev."
  }

  assert {
    condition     = output.resource_quota_name == "devhub-environment-quota"
    error_message = "Expected ResourceQuota name devhub-environment-quota."
  }

  assert {
    condition     = output.service_account_name == "devhub-workload"
    error_message = "Expected workload ServiceAccount devhub-workload."
  }

  assert {
    condition     = length(output.network_policies) == 4
    error_message = "Expected 4 isolation NetworkPolicies."
  }
}

run "rejects_reserved_civicpulse_application" {
  command = plan

  variables {
    application = "civicpulse"
    namespace   = "civicpulse-dev"
  }

  expect_failures = [
    var.application,
  ]
}

run "rejects_direct_civicpulse_namespace" {
  command = plan

  variables {
    application = "orders-api"
    namespace   = "civicpulse"
  }

  expect_failures = [
    var.namespace,
  ]
}

run "rejects_production_environment" {
  command = plan

  variables {
    environment = "production"
  }

  expect_failures = [
    var.environment,
  ]
}

run "rejects_namespace_suffix_mismatch" {
  command = plan

  variables {
    namespace = "orders-api-testing"
  }

  expect_failures = [
    var.namespace,
  ]
}

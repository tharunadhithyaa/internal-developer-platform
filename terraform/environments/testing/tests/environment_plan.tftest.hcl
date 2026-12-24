mock_provider "kubernetes" {}

variables {
  application      = "orders-api"
  environment      = "testing"
  namespace        = "orders-api-testing"
  owner            = "group:default/backend-developers"
  resource_profile = "medium"
  cpu_request      = "250m"
  memory_request   = "256Mi"
  cpu_limit        = "500m"
  memory_limit     = "512Mi"
  max_pods         = 6
}

run "valid_medium_testing_plan" {
  command = plan

  assert {
    condition     = output.namespace == "orders-api-testing"
    error_message = "Expected namespace output to match orders-api-testing."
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

run "rejects_reserved_argocd_name" {
  command = plan

  variables {
    application = "argocd"
    namespace   = "argocd-testing"
  }

  expect_failures = [
    var.application,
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
    namespace = "orders-api-dev"
  }

  expect_failures = [
    var.namespace,
  ]
}

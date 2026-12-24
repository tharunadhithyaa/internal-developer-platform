output "namespace" {
  description = "Isolated development Kubernetes namespace."
  value       = module.namespace.name
}

output "resource_quota_name" {
  description = "Provisioned ResourceQuota name."
  value       = module.resource_quota.resource_quota_name
}

output "limit_range_name" {
  description = "Provisioned LimitRange name."
  value       = module.resource_quota.limit_range_name
}

output "service_account_name" {
  description = "Least-privilege workload ServiceAccount name."
  value       = module.service_account.service_account_name
}

output "network_policies" {
  description = "Baseline NetworkPolicies enforced in the namespace."
  value       = module.network_policy.policy_names
}

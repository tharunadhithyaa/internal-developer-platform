output "resource_quota_name" {
  description = "Name of the provisioned Kubernetes ResourceQuota."
  value       = kubernetes_resource_quota_v1.this.metadata[0].name
}

output "limit_range_name" {
  description = "Name of the provisioned Kubernetes LimitRange."
  value       = kubernetes_limit_range_v1.this.metadata[0].name
}

output "hard_limits" {
  description = "Hard resource limits enforced by the ResourceQuota."
  value       = kubernetes_resource_quota_v1.this.spec[0].hard
}

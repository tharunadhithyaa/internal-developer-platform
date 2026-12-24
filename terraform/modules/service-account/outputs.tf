output "service_account_name" {
  description = "Name of the provisioned least-privilege workload ServiceAccount."
  value       = kubernetes_service_account_v1.workload.metadata[0].name
}

output "role_name" {
  description = "Name of the namespace-scoped Role bound to the ServiceAccount."
  value       = kubernetes_role_v1.workload.metadata[0].name
}

output "role_binding_name" {
  description = "Name of the RoleBinding connecting the ServiceAccount to the scoped Role."
  value       = kubernetes_role_binding_v1.workload.metadata[0].name
}

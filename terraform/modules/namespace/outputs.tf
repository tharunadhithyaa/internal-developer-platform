output "name" {
  description = "Provisioned Kubernetes namespace name."
  value       = kubernetes_namespace_v1.this.metadata[0].name
}

output "uid" {
  description = "Kubernetes UID of the provisioned namespace."
  value       = kubernetes_namespace_v1.this.metadata[0].uid
}

output "labels" {
  description = "Labels applied to the isolated namespace."
  value       = kubernetes_namespace_v1.this.metadata[0].labels
}

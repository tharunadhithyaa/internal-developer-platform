output "policy_names" {
  description = "List of baseline NetworkPolicy resource names enforced in the namespace."
  value = [
    kubernetes_network_policy_v1.default_deny.metadata[0].name,
    kubernetes_network_policy_v1.allow_same_namespace.metadata[0].name,
    kubernetes_network_policy_v1.allow_dns_egress.metadata[0].name,
    kubernetes_network_policy_v1.allow_monitoring_scrape.metadata[0].name,
  ]
}

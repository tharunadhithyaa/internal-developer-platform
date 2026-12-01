# DevHub — Self-Service Internal Developer Platform

> **One portal. Every developer. Automated infrastructure.**

DevHub is a local, cloud-free Internal Developer Platform built with Backstage, FastAPI, containerized Terraform, Argo CD, Prometheus, Grafana, and K3s.

## Repository Structure

- `backstage/` — Developer portal (Software Catalog, Scaffolder, K8s & monitoring views)
- `templates/` — Standardized Node.js (Express) and Python (FastAPI) app templates
- `automation-api/` — FastAPI service validating environment requests and running containerized Terraform
- `terraform/` — Reusable Kubernetes modules (`namespace`, `resource-quota`, `service-account`, `network-policy`)
- `kubernetes/` — Platform RBAC and deployment manifests
- `monitoring/` — Additive `devhub-*` Prometheus `ServiceMonitor` and Grafana dashboard configs
- `scripts/` — Local environment verification and helper scripts
- `tests/` — Integration and end-to-end verification tests
- `docs/` — Architecture, installation, and user guides

## Status

Currently in **Week 1** (Environment setup & repository bootstrap). Detailed setup and architecture docs will be added by Day 7.

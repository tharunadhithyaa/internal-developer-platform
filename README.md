# DevHub — Self-Service Internal Developer Platform

> **One portal. Every developer. Automated infrastructure.**

DevHub is a local, cloud-free portfolio Internal Developer Platform (IDP) that turns manual DevOps setup into a guardrailed self-service workflow: pick an approved template in **Backstage**, validate and provision an isolated Kubernetes environment via **FastAPI + containerized Terraform**, deploy via **Argo CD GitOps**, and monitor health through **Prometheus + Grafana**.

## Architecture at a Glance

```text
Developer
   │
   ▼
Backstage Portal (Catalog + Scaffolder + K8s plugin)
   │
   ├──► Node.js / Python Templates ──► GitHub Repo (generated app)
   │                                         │
   │                                         ▼
   │                                 devhub-gitops-config
   │                                         │
   │                                         ▼
   │                                      Argo CD ──► K3s workloads
   │
   └──► FastAPI Automation API ──► Terraform (Docker) ──► K3s:
                                      Namespace, ResourceQuota, LimitRange,
                                      ServiceAccount, NetworkPolicy

Prometheus (monitoring) ──► Grafana ──► Dashboards linked from Backstage
```

See [docs/architecture.md](docs/architecture.md) for component contracts, cluster isolation rules, and security boundaries.

## Quick Start & Documentation

- **[Architecture & Isolation Rules](docs/architecture.md)** — Component contracts, security guardrails, and shared cluster boundaries.
- **[Local Installation & Troubleshooting Guide](docs/installation.md)** — Pinned versions, `.wslconfig` tuning, `.env` setup, GitHub OAuth setup, PostgreSQL 18 Compose, `port-forward` commands, and screenshot checkpoints.
- **[Portal User Guide](docs/user-guide.md)** — Signing in with GitHub OAuth, scaffolding templates (`/create`), provisioning guarded environments (`/infrastructure`), and troubleshooting tips.
- **[Automation API Guide](automation-api/README.md)** — FastAPI REST contract, Pydantic input/ownership guardrails, `fcntl` state locking, and Terraform dry-run/Docker runner setup.
- **[Terraform Modules Guide](terraform/README.md)** & **[Kubernetes RBAC Guide](kubernetes/README.md)** — Isolated `development`/`testing` HCL compositions, `ResourceQuota`/`LimitRange`/`NetworkPolicy` modules, least-privilege ServiceAccounts, and scoped kubeconfig generation.
- **Verification scripts:** Run `node scripts/validate-templates.mjs` and `bash scripts/verify-week1.sh` through `verify-week6.sh` inside WSL2 Ubuntu from the repo root.

## Pinned Baseline Stack

| Component | Pinned Version | Role |
|---|---|---|
| Kubernetes | K3s `v1.28.11+k3s1` | Existing single-node local cluster (`draken`) |
| Portal Runtime | Node.js `v24.18.0` + Yarn `4.19.0` | Backstage portal & templates |
| Portal Database | `postgres:18-alpine` | Backstage metadata & catalog persistence |
| Automation API | Python `3.14.4` (FastAPI + Pydantic) | Validated provisioning API |
| IaC Runner | `hashicorp/terraform:1.17.2` | Containerized Terraform execution |
| GitOps & Monitoring | Argo CD `v3.5.1` · `kube-prometheus-stack` | Reused shared cluster stack (`argocd` & `monitoring` namespaces) |

## Repository Layout

- `backstage/` — Backstage portal (`packages/{app,backend}` + `catalog/` DevHub entities)
- `templates/` — Standardized Node.js (Express) & Python (FastAPI) Scaffolder template specs (`templates/README.md`)
- `automation-api/` — FastAPI automation service (`routes/`, `services/`, `schemas/`, `security/`, `tests/`)
- `terraform/` — Reusable Kubernetes modules (`namespace`, `resource-quota`, `service-account`, `network-policy`)
- `kubernetes/` — Scoped RBAC manifests and platform K8s configs
- `monitoring/` — Additive `devhub-*` Prometheus `ServiceMonitor` and Grafana dashboard ConfigMaps
- `scripts/` — Environment and milestone verification scripts
- `tests/` — Integration and end-to-end verification tests
- `docs/` — Architecture, installation, user guides, and milestone screenshots

## Milestone Progress

- **Week 1 — Dev Environment & Repo Bootstrap:** Complete (`28/28` checks verified via `scripts/verify-week1.sh`, tagged `v0.1.0-week1`)
- **Week 2 — Backstage + PostgreSQL + Catalog Foundation:** Complete (`31/31` checks verified via `scripts/verify-week2.sh`, tagged `v0.2.0-week2`)
- **Week 3 — GitHub OAuth + Portal Branding:** Complete (`32/32` checks verified via `scripts/verify-week3.sh`, tagged `v0.3.0-week3`)
- **Week 4 — Golden-Path Scaffolder Templates (Node.js & Python):** Complete (`47/47` checks via `scripts/verify-week4.sh`, `49/49` with `--with-smoke`, tagged `v0.4.0-week4`)
- **Week 5 — FastAPI Automation API & Provisioning Guardrails:** Complete (`59` pytest tests, `41/41` checks via `scripts/verify-week5.sh` / `42/42` with `--with-jest`, tagged `v0.5.0-week5`)
- **Week 6 — Terraform Kubernetes Modules & Scoped RBAC:** Complete (`49/49` checks via `scripts/verify-week6.sh`, `63` pytest tests, `9` native `terraform test` checks, live K3s provision/destroy verified, tagged `v0.6.0-week6`)
- **Weeks 7–10 — Argo CD GitOps, Monitoring Dashboards, End-to-End Hardening:** Next (`Week 7` Argo CD GitOps repository, `AppProject`, Kustomize overlays & App-of-Apps sync)

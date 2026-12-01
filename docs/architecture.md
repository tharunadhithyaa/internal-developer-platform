# DevHub Architecture

## 1. End-to-End Flow

```text
Developer
   │
   ▼
Backstage Portal (Catalog + Scaffolder)
   │
   ├──► Node.js (Express) / Python (FastAPI) Template
   │       └──► GitHub App Repo (src, tests, Dockerfile, CI, K8s YAML, catalog-info.yaml)
   │               └──► devhub-gitops-config (Kustomize base + dev/testing overlays)
   │                       └──► Argo CD ──► K3s Workload Namespace
   │
   └──► FastAPI Automation API
           └──► Dockerized Terraform (hashicorp/terraform:1.17.2)
                   └──► K3s Environment (Namespace, ResourceQuota, LimitRange, ServiceAccount, NetworkPolicy)

monitoring/kube-prometheus-stack (Prometheus + Grafana) ──► Linked from Backstage
Backstage Kubernetes Plugin ──► Live pod & deployment status
```

## 2. Component Contracts

| Component | Input | Output |
|---|---|---|
| **Backstage Scaffolder** | Template + validated form fields | Generated app repo on GitHub + `catalog-info.yaml` entry |
| **FastAPI Automation API** | Predefined JSON (`application`, `environment`, `resource_profile`) | Serialized, locked provisioning job + audit history |
| **Containerized Terraform** | Approved `development` / `testing` environment config | Isolated K3s namespace, ResourceQuota, LimitRange, ServiceAccount, NetworkPolicy |
| **Argo CD** | `devhub-gitops-config` repo manifests | Reconciled workloads inside isolated namespaces |
| **Prometheus & Grafana** | Additive `devhub-*` `ServiceMonitor`s & dashboards | Metrics & dashboards in shared `monitoring` stack |
| **Backstage K8s Plugin** | Catalog annotations (`backstage.io/kubernetes-id`, namespace) | Live deployment & pod health inside Backstage |

## 3. Shared Cluster Isolation Rules

DevHub runs on an existing local K3s node (`draken`) alongside live workloads:

1. **`civicpulse` is strictly off-limits:** DevHub never reads, writes, restarts, or modifies any resource in the `civicpulse` namespace or its app-specific Prometheus/Grafana pods.
2. **Additive `monitoring` integration only:** Read-only inspection confirmed:
   - `monitoring/kube-prometheus-stack-prometheus` sets `serviceMonitorSelector: {}`, `serviceMonitorNamespaceSelector: {}`, and `podMonitorSelector: {}`.
   - `monitoring/kube-prometheus-stack-grafana` runs a sidecar watching `NAMESPACE=ALL` for `ConfigMap`/`Secret` resources labeled `grafana_dashboard=1`.
   - Therefore, DevHub adds only clearly prefixed `devhub-*` `ServiceMonitor` and dashboard `ConfigMap` objects without editing existing Helm releases or deploying duplicate Prometheus/Grafana stacks.
3. **Scoped `argocd` usage:** DevHub will create dedicated `devhub-*` Argo CD `AppProject` and `Application` objects restricted to `devhub-gitops-config` and DevHub namespaces, leaving `civicpulse` and `argocd` core configs untouched.
4. **Access pattern:** Argo CD and Grafana UIs are accessed locally via `kubectl port-forward` (no Ingress controller changes required).

## 4. Two-Repository Separation

- [`internal-developer-platform`](https://github.com/tharunadhithyaa/internal-developer-platform): Portal (`backstage/`), Scaffolder templates (`templates/`), FastAPI service (`automation-api/`), Terraform modules (`terraform/`), docs, and verification tests.
- [`devhub-gitops-config`](https://github.com/tharunadhithyaa/devhub-gitops-config): Declarative Kubernetes overlays (`applications/`, `environments/`) and Argo CD manifests (`argocd/projects/`, `argocd/applications/`).

## 5. Non-Negotiable Security Guardrails

1. **Least privilege:** Backstage and FastAPI never receive `cluster-admin`; provisioning, deployment, and read-only monitoring use separate scoped ServiceAccounts/Roles.
2. **Strict input validation:** FastAPI accepts only predefined Pydantic-validated inputs (`application`, `environment`, `resource_profile`) — never arbitrary Terraform CLI flags or shell strings.
3. **Serialized Terraform state:** Concurrent Terraform applies are blocked via locking; Terraform executes inside ephemeral non-root `hashicorp/terraform:1.17.2` containers.
4. **GitOps single writer:** Running workloads are mutated exclusively through Argo CD (`devhub-gitops-config`), never ad-hoc `kubectl apply`.
5. **Ownership-checked cleanup:** Environment deletion verifies ownership and dependencies first and can never delete shared infrastructure or production namespaces.
6. **Zero committed secrets:** Secrets live only in ignored local `.env` files or Kubernetes Secrets; `.env.example` provides non-sensitive templates.

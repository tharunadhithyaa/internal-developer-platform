# DevHub Application Templates Contract

> **Status:** Design contract finalized in **Week 2 (Day 6)**. Template implementations (`nodejs-template`, `python-template`) will be built in **Week 4** and connected to GitHub auto-publishing in **Week 5**.

## 1. Template Catalog

| Template | Directory | Runtime & Framework | Target Port |
|---|---|---|---|
| **Node.js Service** | `templates/nodejs-template/` | Node.js `24-alpine` · Express | `8080` |
| **Python Service** | `templates/python-template/` | Python `3.12-slim` · FastAPI | `8080` |

Both templates use `apiVersion: scaffolder.backstage.io/v1beta3` and reuse the Scaffolder actions already verified in our Backstage backend:
`fetch:template` → `publish:github` (Week 5) → `catalog:register` → `notification:send`.

## 2. Scaffolder Form Schema & Validation Rules

All inputs are validated at **both** the Backstage UI/JSON-Schema layer and the FastAPI Automation API Pydantic layer:

| Field | Type | Validation / Allowed Values | Purpose |
|---|---|---|---|
| `name` | `string` | Regex: `^[a-z][a-z0-9-]{1,28}[a-z0-9]$` (3–30 chars, lowercase DNS label) | App, repo, K8s label, and Argo CD app name |
| `description` | `string` | `10`–`200` characters | Repo and `catalog-info.yaml` description |
| `language` | `string` | Fixed per template (`nodejs` or `python`) | Selects runtime image & catalog label |
| `owner` | `string` | `OwnerPicker` (e.g. `group:default/backend-developers`) | Catalog ownership & cleanup check |
| `environment` | `string` | Enum: `development` \| `testing` (default `development`) | Selects initial K3s namespace & overlay |
| `databaseRequired` | `boolean` | `true` \| `false` (default `false`) | Includes DB config/env hints when `true` |
| `monitoringEnabled` | `boolean` | `true` \| `false` (default `true`) | Exposes `/metrics` & Prometheus annotations |

### Reserved Names (Rejected by Both UI & API)
To protect existing cluster and platform namespaces, the following names are explicitly forbidden:
`default`, `kube-system`, `kube-public`, `kube-node-lease`, `argocd`, `monitoring`, `civicpulse`, `devhub`, `traefik`, `postgres`.

## 3. Generated Repository Structure

Every scaffolded repository must match this contract:

```text
<app-name>/
├── src/                  # Express (src/server.js) or FastAPI (src/main.py) with /health & /metrics
├── tests/                # Unit tests verifying /health and error handling
├── Dockerfile            # Non-root container image pinned to LTS base tag
├── package.json | requirements.txt
├── .github/workflows/ci.yaml   # Test + Docker build validation
├── kubernetes/
│   ├── deployment.yaml   # Readiness/liveness probes on /health + resource requests/limits
│   └── service.yaml      # ClusterIP Service targeting port 8080
├── catalog-info.yaml     # Backstage entity with Module 2 annotations
└── README.md
```

## 4. Cross-Module Alignment (Backstage ↔ FastAPI ↔ Terraform ↔ Argo CD)

| Concept | Convention |
|---|---|
| **K3s Namespace** | `<app>-dev` (`development`) or `<app>-testing` (`testing`) |
| **Backstage Annotations** | `github.com/project-slug: tharunadhithyaa/<app>`<br>`backstage.io/kubernetes-id: <app>`<br>`backstage.io/kubernetes-namespace: <app>-dev` *(or `-testing`)* |
| **Required Endpoints** | `GET /health` → `200 OK` `{"status":"ok","service":"<app>"}`<br>`GET /metrics` → Prometheus text format (when `monitoringEnabled: true`) |
| **Resource Profiles** | `small`: `100m` CPU / `128Mi` RAM · `medium`: `250m` / `256Mi` · `large`: `500m` / `512Mi` |
| **GitOps Path (Week 8)** | `devhub-gitops-config/applications/<app>/{base,overlays/{development,testing}}` |

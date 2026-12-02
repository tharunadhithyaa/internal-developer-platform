# DevHub Application Templates Contract

> **Status:** Implemented and verified in **Week 4** (`nodejs-express-microservice` & `python-fastapi-microservice`, connected end-to-end to `publish:github` and `catalog:register`). Terraform provisioning hooks and `devhub-gitops-config` overlays follow in **Weeks 5–8**.

## 1. Template Catalog

| Template | Catalog `metadata.name` | Directory | Rendering Mode | Runtime & Framework | Target Port |
|---|---|---|---|---|---|
| **Node.js Microservice (Express)** | `nodejs-express-microservice` | `templates/nodejs-template/` | Direct `nunjitsu` rendering | Node.js `24-alpine` · Express | `8080` |
| **Python Microservice (FastAPI)** | `python-fastapi-microservice` | `templates/python-template/` | `templateFileExtension: true` (`.njk` stripped on fetch) | Python `3.12-slim` · FastAPI | `8080` |

Both templates use `apiVersion: scaffolder.backstage.io/v1beta3` and execute the verified workflow:
`fetch:template` → `publish:github` (`protectDefaultBranch: false`, configurable `private`/`public` visibility) → `catalog:register` → `notification:send` (`optional: true`).

## 2. Scaffolder Form Schema & Validation Rules

All inputs are enforced at **both** the Backstage UI/RJSF layer (`@rjsf/validator-ajv8`) and the Scaffolder backend (`jsonschema`), and will mirror the FastAPI Automation API Pydantic contract in Week 5:

| Field | Type | Validation / Allowed Values | Purpose |
|---|---|---|---|
| `name` | `string` | Regex: `^[a-z][a-z0-9-]{1,28}[a-z0-9]$` (3–30 chars, lowercase DNS label) + reserved-name block | App, K8s `backstage.io/kubernetes-id`, and namespace prefix |
| `description` | `string` | `10`–`200` characters, pattern `\S` (non-whitespace required) | Repo and `catalog-info.yaml` description |
| `language` | `string` | Fixed per template (`nodejs` or `python`) | Selects runtime image & catalog tag/annotation |
| `owner` | `string` | `OwnerPicker` (`allowArbitraryValues: false`) + pattern `^(group\|user):[a-z0-9-]+/[a-z0-9][a-z0-9._-]*$` | Catalog ownership & notification recipient |
| `environment` | `string` | Enum: `development` \| `testing` (default `development`) | Selects initial K3s namespace suffix (`-dev` / `-testing`) |
| `databaseRequired` | `boolean` | `true` \| `false` (default `false`) | Wires optional `DATABASE_URL` health metadata & secret ref |
| `monitoringEnabled` | `boolean` | `true` \| `false` (default `true`) | Exposes `/metrics` (`prom-client` / `prometheus-client`) & Pod scrape annotations |
| `repoUrl` | `string` | `RepoUrlPicker` (`allowedHosts: ['github.com']`, `allowedOwners: ['tharunadhithyaa']`) + query regex enforcing lowercase DNS repo name under `tharunadhithyaa` | Destination GitHub repository URL |
| `repoVisibility` | `string` | Enum: `private` \| `public` (default `private`) | GitHub visibility passed to `publish:github` |

### Reserved Names (Rejected by Both UI & API)
To protect existing cluster and platform namespaces, the following names are explicitly forbidden via JSON Schema `not.enum`:
`default`, `kube-system`, `kube-public`, `kube-node-lease`, `argocd`, `monitoring`, `civicpulse`, `devhub`, `traefik`, `postgres`.

## 3. Generated Repository Structure

Every scaffolded repository matches this layout (with `.njk` suffixes stripped cleanly on Python templates):

```text
<app-name>/
├── src/                        # Express (src/server.js) or FastAPI (src/main.py) with /health & optional /metrics
├── tests/                      # Built-in node:test (tests/server.test.js) or pytest + TestClient (tests/test_main.py)
├── Dockerfile                  # Non-root container image (UID 1000) pinned to node:24-alpine or python:3.12-slim
├── package.json | requirements.txt (+ requirements-dev.txt & pytest.ini for Python)
├── .github/workflows/ci.yaml   # Syntax check + unit tests + docker build verification
├── kubernetes/
│   ├── deployment.yaml         # /health readiness/liveness probes, securityContext, CPU/RAM requests & limits
│   └── service.yaml            # ClusterIP Service (80 -> 8080) with backstage.io/kubernetes-id
├── catalog-info.yaml           # Backstage Component (system: devhub-platform) with GitHub + K8s annotations
└── README.md
```

## 4. Cross-Module Alignment & Validation

| Concept | Convention |
|---|---|
| **K3s Namespace** | `<app>-dev` (`development`) or `<app>-testing` (`testing`) |
| **Backstage Annotations** | `github.com/project-slug: tharunadhithyaa/<app>`<br>`backstage.io/kubernetes-id: <app>`<br>`backstage.io/kubernetes-namespace: <app>-dev` *(or `-testing`)* |
| **Required Endpoints** | `GET /health` → `200 OK` `{"status":"ok","service":"<app>",...}`<br>`GET /metrics` → Prometheus text exposition format (when `monitoringEnabled: true`) |
| **Resource Profiles** | `small`: `100m` CPU / `128Mi` RAM · `medium`: `250m` / `256Mi` · `large`: `500m` / `512Mi` |
| **GitOps Path (Week 8)** | `devhub-gitops-config/applications/<app>/{base,overlays/{development,testing}}` |

Run automated validation (`v1beta3` schemas, dual AJV/`jsonschema` guardrails, dry-rendering, and live Backstage checks):

```bash
node scripts/validate-templates.mjs
bash scripts/verify-week4.sh            # add --with-smoke to run live npm test + containerized pytest
```

# DevHub — Portal User Guide

Welcome to **DevHub**, your self-service Internal Developer Platform portal running locally on Backstage (`http://localhost:3000`).

---

## 1. Signing In (GitHub OAuth & Local Guest Fallback)

1. Start PostgreSQL and Backstage from WSL2 Ubuntu:
   ```bash
   cd /mnt/d/Project/DevHub/internal-developer-platform
   docker compose up -d
   bash scripts/start-backstage.sh
   ```
   Wait ~60–90 seconds until `http://localhost:7007/.backstage/health/v1/readiness` returns `{"status":"ok"}` (`start-backstage.sh` verifies Postgres connectivity and port availability automatically before starting).
2. Open `http://localhost:3000/` in your browser.
3. Click **ENTER** on the **GitHub** sign-in card and authorize **DevHub Local Portal**.
4. Verify your signed-in identity under **Settings** (bottom-left sidebar):
   - User entity: `user:default/tharunadhithyaa` (`Tharun Adhithyaa`)
   - Group memberships: `platform-team`, `backend-developers`
5. *(For headless CLI/verification scripts only)* — The **Guest** provider remains enabled in development so automated API checks in `scripts/verify-week*.sh` can obtain a local read token without manual browser interaction.

---

## 2. Navigating the Portal (All 7 Module 1 Workspaces)

All seven platform sections are accessible from the left **DevHub** sidebar:

| Sidebar Entry | Route | Purpose |
| :--- | :--- | :--- |
| **Home** | `/` | Search bar, **Getting Started with DevHub** card, **Toolkit** shortcuts, **Starred Entities**, **World Clock** (`IST`, `UTC`, `NYC`, `LON`), **Most Visited**, and **Recently Visited**. |
| **Catalog** | `/catalog` | Browse registered DevHub systems (`devhub-platform`, `commerce-services`), components (`devhub-portal`, `devhub-automation-api`, `payment-api`, `inventory-api`, `customer-api`), REST APIs, teams, and starred favorites. |
| **Create...** | `/create` | Self-service Software Templates / Scaffolder wizard hosting **Node.js Microservice (Express)** and **Python Microservice (FastAPI)** per [templates/README.md](../templates/README.md). |
| **Docs** | `/docs` | Technical documentation index (TechDocs). |
| **Infrastructure** | `/infrastructure` | Live Automation API (`:8000` via `/api/proxy/automation-api`) integration: environment guardrails, `small`/`medium`/`large` resource profiles, dry-run/Terraform provisioning form, and ownership-checked environment teardown & job history. |
| **Deployments** | `/deployments` | Argo CD GitOps workflow tracking [`devhub-gitops-config`](https://github.com/tharunadhithyaa/devhub-gitops-config), copyable `kubectl port-forward` command (`8081:443`), and sample catalog workloads ahead of **Week 8** automated App-of-Apps sync. |
| **Monitoring** | `/monitoring` | Shared `kube-prometheus-stack` observability overview (`monitoring` namespace), copyable Grafana `kubectl port-forward` command (`3001:80`, avoiding Backstage on `:3000`), and **Week 9** additive `devhub-*` dashboard roadmap. |

---

## 3. Scaffolding a New Microservice (`/create`)

1. Open **`http://localhost:3000/create`** after signing in with GitHub.
2. Choose either **Node.js Microservice (Express)** (`node:24-alpine`) or **Python Microservice (FastAPI)** (`python:3.12-slim`).
3. Complete the 3 guarded form steps:
   - **Service Details:** Enter a lowercase DNS-safe `Service Name` (`^[a-z][a-z0-9-]{1,28}[a-z0-9]$`; reserved names such as `argocd`, `civicpulse`, `default`, `devhub`, `kube-system`, and `postgres` are blocked), a non-whitespace `Description` (10–200 chars), `Owning Team` (`OwnerPicker`), and `Target Environment` (`development` or `testing`).
   - **Platform Capabilities:** Choose whether `DATABASE_URL` support (`databaseRequired`) and Prometheus `/metrics` instrumentation (`monitoringEnabled`, enabled by default) should be wired in.
   - **Repository & Visibility:** Pick a destination repository under `github.com/tharunadhithyaa` and choose `Private` (recommended) or `Public`.
4. Review and click **Create**. Backstage executes `fetch:template`, creates and pushes the GitHub repository on `main` (`protectDefaultBranch: false`), auto-registers `catalog-info.yaml` in DevHub Catalog, and emits an owner notification.
5. *(Cleanup tip)* If you delete a test repository from GitHub (`gh repo delete`), open that entity in DevHub Catalog first → `⋮` menu → **Unregister entity** so Backstage stops polling the deleted URL.

---

## 4. Provisioning & Managing Environments (`/infrastructure`)

1. Start Backstage (`Tab 1`) and the FastAPI Automation API (`Tab 2`):
   ```bash
   # Tab 1
   cd /mnt/d/Project/DevHub/internal-developer-platform
   docker compose up -d
   bash scripts/start-backstage.sh

   # Tab 2
   cd /mnt/d/Project/DevHub/internal-developer-platform
   bash scripts/start-automation-api.sh
   ```
2. Wait until `http://localhost:7007/.backstage/health/v1/readiness` and `http://127.0.0.1:8000/health` both return `{"status":"ok"}`.
3. Open **`http://localhost:3000/infrastructure`** in your browser.
4. Inspect the live Automation API status badge (`terraformMode: dry-run` by default, or `docker` when `TERRAFORM_MODE=docker` is enabled after running `kubectl apply -f kubernetes/rbac/` and `bash scripts/generate-devhub-kubeconfig.sh`), then submit a guarded request:
   - **Application:** `3–30` lowercase DNS characters (`^[a-z][a-z0-9-]{1,28}[a-z0-9]$`); reserved names (`argocd`, `civicpulse`, `default`, `devhub`, `kube-node-lease`, `kube-public`, `kube-system`, `monitoring`, `postgres`, `traefik`) are rejected (`422`).
   - **Environment:** `development` (`<app>-dev`) or `testing` (`<app>-testing`). `production` is blocked.
   - **Resource Profile:** `small` (`100m` / `128Mi`), `medium` (`250m` / `256Mi`), or `large` (`500m` / `512Mi`).
   - **Owner:** Defaults to your signed-in Backstage entity reference (e.g. `group:default/backend-developers` or `user:default/tharunadhithyaa`).
5. Review the audit job history table on `/infrastructure` and click **Destroy** on an active environment row to verify ownership-checked teardown (`X-DevHub-Owner`).
6. Interactive OpenAPI documentation is also available directly at `http://127.0.0.1:8000/docs`.

---

## 5. Clean Shutdown & Daily Checks

- **Clean shutdown:** Press **`Ctrl+C`** in both terminals running `scripts/start-backstage.sh` and `scripts/start-automation-api.sh` and wait until each shell prompt returns so Node (`:3000`, `:7007`) and Uvicorn (`:8000`) release their ports cleanly.
- **Automated milestone gates (run while Tab 1 Backstage and Tab 2 Automation API are live):**
  ```bash
  cd /mnt/d/Project/DevHub/internal-developer-platform
  bash scripts/verify-week3.sh
  bash scripts/verify-week4.sh --with-smoke
  bash scripts/verify-week5.sh --with-jest
  bash scripts/verify-week6.sh
  ```
  `verify-week3.sh` checks Week 3 OAuth, routing, ESLint, and Jest (`32/32` checks). `verify-week4.sh` verifies `GITHUB_TOKEN` scopes (`repo`, `workflow`), dual AJV/`jsonschema` guardrails (`scripts/validate-templates.mjs`), all Node.js/Python template files, live `/create` and Scaffolder API actions (`47/47` checks, or `49/49` with `--with-smoke` live tests). `verify-week5.sh` checks all `automation-api` files, bytecode compilation, `pytest` guardrail/lock/contract tests, Backstage proxy/OpenAPI config, `tsc --noEmit`, ESLint, Portal Jest tests (`--with-jest`), and live `:8000` / `:7007` / `:3000/infrastructure` checks (`41/41` default, or `42/42` with `--with-jest`). `verify-week6.sh` validates all 4 HCL modules and `development`/`testing` roots via `hashicorp/terraform:1.17.2`, RBAC `auth can-i` bounds, `63` `pytest` checks, and an isolated live K3s provision/destroy smoke run (`49/49` checks).

---

## 6. Troubleshooting Notes

| Symptom | Cause & Resolution |
| :--- | :--- |
| **`AuthConnectionError: Auth refresh request failed. TypeError: Failed to fetch` on `http://localhost:3000`** | Frontend `:3000` becomes ready 60–120 seconds before backend `:7007` finishes Postgres/plugin startup, or `devhub-postgres` is stopped, or `127.0.0.1:3000` was used instead of `localhost:3000`. Wait until `http://localhost:7007/.backstage/health/v1/readiness` returns `{"status":"ok"}`, always browse `http://localhost:3000`, and hard-refresh (`Ctrl+F5`). |
| **`Automation API unreachable` on `/infrastructure` or `:8000` checks fail** | Ensure Tab 2 is running `bash scripts/start-automation-api.sh` and `http://127.0.0.1:8000/health` returns `200 OK`. Requests from Backstage `/infrastructure` route through `/api/proxy/automation-api` on `:7007`, so `:7007` must also be ready. |
| **Live `TERRAFORM_MODE=docker` apply fails with kubeconfig or `401` error** | Run `kubectl apply -f kubernetes/rbac/` once, refresh your scoped token via `bash scripts/generate-devhub-kubeconfig.sh`, and confirm Tab 2 was started with `TERRAFORM_MODE=docker` (checking `.env` does not override it back to `dry-run`). |
| **GitHub OAuth `404` on `/login/oauth/authorize`** | Verify the app is registered under GitHub **Settings → Developer settings → OAuth Apps** (not *GitHub Apps*), callback URL is `http://localhost:7007/api/auth/github/handler/frame`, and `AUTH_GITHUB_CLIENT_ID` in `.env` has exact 20-character `Ov23li...` format with no leftover placeholder prefix or CRLF. |
| **Scaffolder `publish:github` fails with `401` / `403` / `404`** | Ensure root `.env` defines a non-placeholder `GITHUB_TOKEN` with `repo` and `workflow` scopes (needed to push `.github/workflows/ci.yaml`), verify the target repository does not already exist on GitHub, and keep `protectDefaultBranch: false` for private personal repositories. |
| **Unrendered `.njk` / IDE Python errors in `templates/python-template/`** | Python skeleton templates intentionally use `.njk` suffixes (`src/main.py.njk`, `tests/test_main.py.njk`) and `templateFileExtension: true` on `fetch:template` so Pylance does not misparse template syntax while Backstage strips `.njk` during generation. |
| **Catalog shows unexpected example component (`backstage`)** | Check `curl` / Catalog API; starter seeds from before `app-config.yaml` customization can persist in Postgres and can be removed cleanly via Catalog REST API (`DELETE /api/catalog/entities/by-uid/<uid>`). |
| **Console warnings in DevTools (`F12`)** | Custom DevHub pages use `ReactRouterV6PageRouter` and JSX `IconBundleBlueprint` elements cleanly; remaining `findDOMNode`, `defaultProps`, `CatalogTableToolbar` `h2`-in-`h5`, `@material-table/core` column stability, and `@backstage/ui` `Focusable` notices trace to upstream `node_modules` packages (`@material-ui/core` v4, `@material-table/core`, `react-grid-layout`, `@backstage/plugin-*`) rather than custom DevHub code. |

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
| **Create...** | `/create` | Self-service Software Templates / Scaffolder wizard. Full Node.js (Express) and Python (FastAPI) Golden-Path microservice templates ship in **Week 4** per [templates/README.md](../templates/README.md). |
| **Docs** | `/docs` | Technical documentation index (TechDocs). |
| **Infrastructure** | `/infrastructure` | Overview of allowed K3s `dev`/`staging` environment profiles, containerized Terraform (`hashicorp/terraform:1.17.2`) state locking, `civicpulse` isolation guardrails, and upcoming **Week 5–6** Automation API hooks. |
| **Deployments** | `/deployments` | Argo CD GitOps workflow tracking [`devhub-gitops-config`](https://github.com/tharunadhithyaa/devhub-gitops-config), copyable `kubectl port-forward` command (`8081:443`), and sample catalog workloads ahead of **Week 8** automated App-of-Apps sync. |
| **Monitoring** | `/monitoring` | Shared `kube-prometheus-stack` observability overview (`monitoring` namespace), copyable Grafana `kubectl port-forward` command (`3001:80`, avoiding Backstage on `:3000`), and **Week 9** additive `devhub-*` dashboard roadmap. |

---

## 3. Clean Shutdown & Daily Checks

- **Clean shutdown:** Press **`Ctrl+C`** in the terminal running `scripts/start-backstage.sh` and wait until the shell prompt returns so Node workers release ports `3000` and `7007` cleanly.
- **Automated milestone gate (run while Backstage is live in Tab 1):**
  ```bash
  cd /mnt/d/Project/DevHub/internal-developer-platform
  bash scripts/verify-week3.sh
  ```
  Verifies `.env` OAuth formatting (without echoing secrets), `config:check`, `tsc --noEmit`, ESLint, Jest unit tests, `devhub-postgres` health, backend readiness, OAuth redirects, all 7 routes (`HTTP 200`), and Catalog entity cleanliness (`32/32` checks).

---

## 4. Troubleshooting Notes

| Symptom | Cause & Resolution |
| :--- | :--- |
| **`ERR_CONNECTION_REFUSED` on `:7007` (`/api/auth/github/refresh`)** | Frontend `:3000` compiles ~60s before backend `:7007` finishes migrations and binds, or `devhub-postgres` is stopped. Ensure `docker compose up -d` ran and wait for `http://localhost:7007/.backstage/health/v1/readiness` -> `{"status":"ok"}`. |
| **GitHub OAuth `404` on `/login/oauth/authorize`** | Verify the app is registered under GitHub **Settings → Developer settings → OAuth Apps** (not *GitHub Apps*), callback URL is `http://localhost:7007/api/auth/github/handler/frame`, and `AUTH_GITHUB_CLIENT_ID` in `.env` has exact 20-character `Ov23li...` format with no leftover placeholder prefix or CRLF. |
| **Catalog shows unexpected example component (`backstage`)** | Check `curl` / Catalog API; starter seeds from before `app-config.yaml` customization can persist in Postgres and can be removed cleanly via Catalog REST API (`DELETE /api/catalog/entities/by-uid/<uid>`). |
| **Console warnings in DevTools (`F12`)** | Custom DevHub pages use `ReactRouterV6PageRouter` and JSX `IconBundleBlueprint` elements cleanly; remaining `findDOMNode`, `defaultProps`, `CatalogTableToolbar` `h2`-in-`h5`, `@material-table/core` column stability, and `@backstage/ui` `Focusable` notices trace to upstream `node_modules` packages (`@material-ui/core` v4, `@material-table/core`, `react-grid-layout`, `@backstage/plugin-*`) rather than custom DevHub code. |

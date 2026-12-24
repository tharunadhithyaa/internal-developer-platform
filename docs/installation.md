# DevHub Installation & Local Setup Guide

## 1. Hardware & OS Baseline

- **Host:** Windows 11 (16 GB RAM), WSL2 (`2.7.12.0`), Ubuntu `26.04 LTS`
- **Workspace root:** `D:\Project\DevHub` (`/mnt/d/Project/DevHub` inside WSL2)
- **Docker storage:** `D:\Docker\DockerDesktopWSL`

## 2. Verified Pinned Tool Versions

| Tool | Version | Purpose |
|---|---|---|
| Node.js / Yarn | `v24.18.0` / `4.19.0` (Corepack `0.35.0`) | Backstage portal (`^24.15.0`, Yarn `>=4.4.1`) |
| Python | `3.14.4` + `python3.14-venv` + `pip 25.1.1` | FastAPI automation API & template tests |
| Build tools | `gcc 15.2.0`, `GNU Make 4.4.1`, `jq 1.8.1` | Native Node/Python builds & JSON scripts |
| Docker / Compose | `29.8.0` / `v5.5.1` | Postgres 18 & containerized Terraform |
| Terraform image | `hashicorp/terraform:1.17.2` | Isolated non-root Terraform runner |
| PostgreSQL image | `postgres:18-alpine` | Backstage metadata database |
| Git / GitHub CLI | `2.53.0` / `gh 2.106.0` | Dual-repo workflows & GitHub auth |
| Kubernetes / Argo CD | K3s `v1.28.11+k3s1`, `kubectl v1.36.1`, `argocd v3.5.1` | Existing local cluster & GitOps engine |

## 3. WSL2 Tuning & Known Gotchas Solved

### A. Memory Cap (`.wslconfig`) for 16 GB RAM
To prevent WSL2 page caching from exhausting host RAM alongside K3s + Backstage, `%USERPROFILE%\.wslconfig` caps the VM:

```ini
[wsl2]
memory=8GB
swap=4GB

[experimental]
autoMemoryReclaim=gradual
```

Apply changes in Windows PowerShell by quitting Docker Desktop first, running `wsl --shutdown`, then reopening Docker Desktop and Ubuntu.

### B. Avoiding the `/Docker/host` `/proc/mounts` Crash in K3s
When Docker Desktop is installed under a Windows username containing a space (for example `C:\Users\Tharun Adhithyaa\...`), its `/Docker/host` 9p mount leaves an unescaped space in `/proc/mounts` options. Kubelet fails `ContainerManager` startup with `wrong number of fields (expected 6, got 7)`.

1. Protect `k3s.service` across reboots via `/etc/systemd/system/k3s.service.d/10-umount-docker-host.conf`:
   ```ini
   [Service]
   ExecStartPre=-/usr/bin/umount -l /Docker/host
   ```
2. Keep Docker Hub credential lookup working without `/Docker/host` by symlinking `docker-credential-desktop.exe` from `/mnt/c`:
   ```bash
   sudo ln -sf "/mnt/c/Users/Tharun Adhithyaa/AppData/Local/Programs/DockerDesktop/resources/bin/docker-credential-desktop.exe" /usr/local/bin/docker-credential-desktop.exe
   ```

### C. NTFS `/mnt/d` Git File-Mode Setting
Inside both repositories on `/mnt/d`, `git config core.fileMode false` prevents Windows NTFS permission bits from creating noisy diffs, and `.gitattributes` enforces LF line endings (`* text=auto eol=lf`).

## 4. Local Database Setup (PostgreSQL 18)

1. Copy the template and set a real local password (and custom port such as `5433` if Windows already binds `5432`):
   ```bash
   cd /mnt/d/Project/DevHub/internal-developer-platform
   cp .env.example .env
   ```
2. Edit `.env` locally (never commit `.env` or share it):
   - Set `POSTGRES_PASSWORD` to your chosen local password.
   - Set `POSTGRES_PORT=5433` if port `5432` is occupied/reserved on Windows.
3. Start and verify PostgreSQL:
   ```bash
   docker compose up -d
   docker compose ps
   ```

> **Note on PostgreSQL 18:** Official `postgres:18-alpine` images set `PGDATA=/var/lib/postgresql/18/docker` and declare `VOLUME /var/lib/postgresql`. `docker-compose.yml` mounts `devhub_postgres_data` directly at `/var/lib/postgresql` and limits container RAM to `512m`.

## 5. Running the Backstage Portal (`Week 2+`)

1. Ensure `backstage/app-config.local.yaml` exists (ignored by Git):
   ```bash
   cp -n backstage/app-config.local.yaml.example backstage/app-config.local.yaml
   ```
2. Start PostgreSQL and launch Backstage (`app` on `:3000` and `backend` on `:7007`):
   ```bash
   cd /mnt/d/Project/DevHub/internal-developer-platform
   docker compose up -d
   bash scripts/start-backstage.sh
   ```
   `scripts/start-backstage.sh` automatically checks PostgreSQL reachability (`POSTGRES_HOST:POSTGRES_PORT`) and ensures ports `3000` and `7007` are free before booting. Wait until `http://localhost:7007/.backstage/health/v1/readiness` returns `{"status":"ok"}` (`~60–90s` after Rspack compiles) before signing in at `http://localhost:3000`.
3. **Clean shutdown (WSL2 tip):** Always stop `start-backstage.sh` with `Ctrl+C` and wait for your bash prompt to return. Closing a WSL terminal directly can leave detached Node processes holding `:3000` or `:7007`.
4. **Slow `/mnt/d` installs:** If running `yarn install` over WSL2 `/mnt/d`, throttle concurrency to prevent `9p` `ENOMEM`:
   ```bash
   UV_THREADPOOL_SIZE=1 YARN_TASK_POOL_MODE=async YARN_TASK_POOL_CONCURRENCY=1 NODE_OPTIONS="--max-old-space-size=3072" yarn install
   ```

### GitHub OAuth App Setup (Week 3)

1. Open GitHub **Settings → Developer settings → OAuth Apps → New OAuth App** (`DevHub Local Portal`):
   - **Homepage URL:** `http://localhost:3000`
   - **Authorization callback URL:** `http://localhost:7007/api/auth/github/handler/frame`
2. Store the generated **Client ID** (`20` chars, e.g. `Ov23li...`) and **Client Secret** in root `.env` (`AUTH_GITHUB_CLIENT_ID` and `AUTH_GITHUB_CLIENT_SECRET`, gitignored).
3. Ensure `backstage/catalog/org.yaml` matches your GitHub username (`tharunadhithyaa`) so Backstage's `userIdMatchingUserEntityAnnotation` / `usernameMatchingUserEntityName` resolvers map your OAuth identity cleanly.
4. Run `bash scripts/verify-week3.sh` while Backstage is running (`32/32` checks) and capture `docs/screenshots/05b-backstage-github-oauth.png`.

### Scaffolder GitHub Integration & Template Validation (Week 4)

1. Generate a GitHub Personal Access Token (classic) with **`repo`** and **`workflow`** scopes (the `workflow` scope is required so `publish:github` can push `.github/workflows/ci.yaml`).
2. Save `GITHUB_TOKEN=<your_token>` in root `.env` (gitignored).
3. Verify the token safely without echoing it (`HTTP 200` and `repo, workflow` scopes):
   ```bash
   python3 - <<'PY'
   import json, pathlib, urllib.request
   tok = dict(l.split("=", 1) for l in pathlib.Path(".env").read_text().splitlines() if "=" in l and not l.lstrip().startswith("#"))["GITHUB_TOKEN"].strip()
   req = urllib.request.Request("https://api.github.com/user", headers={"Authorization": f"Bearer {tok}", "Accept": "application/vnd.github+json"})
   with urllib.request.urlopen(req, timeout=10) as r:
       print("HTTP:", r.status, "login:", json.loads(r.read().decode()).get("login"), "scopes:", r.headers.get("x-oauth-scopes"))
   PY
   ```
4. Validate both Golden-Path templates and run the live Week 4 gate (`47/47` default checks or `49/49` with `--with-smoke`):
   ```bash
   node scripts/validate-templates.mjs
   bash scripts/verify-week4.sh --with-smoke
   ```

### FastAPI Automation API Setup & Backstage Proxy (Week 5)

1. Create the isolated Python virtualenv inside `automation-api/` (uses Python `3.14.4` without polluting system Python):
   ```bash
   cd /mnt/d/Project/DevHub/internal-developer-platform/automation-api
   python3 -m venv .venv
   .venv/bin/pip install -r requirements-dev.txt
   ```
2. Non-secret defaults (`AUTOMATION_API_HOST=127.0.0.1`, `AUTOMATION_API_PORT=8000`, `TERRAFORM_IMAGE=hashicorp/terraform:1.17.2`, `TERRAFORM_MODE=dry-run`) are documented in `.env.example` and loaded via Pydantic `Settings` (`automation-api/app/config.py`).
3. Start the Automation API in a second WSL terminal alongside Backstage (`Tab 1`):
   ```bash
   cd /mnt/d/Project/DevHub/internal-developer-platform
   bash scripts/start-automation-api.sh
   ```
4. With Backstage (`Tab 1`) and the Automation API (`Tab 2`) running, run the Week 5 verification suite (`41/41` default checks or `42/42` with `--with-jest`):
   ```bash
   cd /mnt/d/Project/DevHub/internal-developer-platform
   bash scripts/verify-week5.sh --with-jest
   ```

### Terraform Kubernetes Modules & Least-Privilege RBAC (Week 6)

1. Apply DevHub control-plane namespace (`devhub`) and scoped RBAC (`devhub-provisioner`, `devhub-k8s-viewer`) to K3s:
   ```bash
   cd /mnt/d/Project/DevHub/internal-developer-platform
   kubectl apply -f kubernetes/rbac/
   ```
2. Generate a short-lived gitignored kubeconfig (`devhub-provisioner.kubeconfig`, `24h` default TTL):
   ```bash
   bash scripts/generate-devhub-kubeconfig.sh
   ```
3. To execute live K3s Terraform operations from Tab 2 (when `.env` does not force `TERRAFORM_MODE=dry-run`):
   ```bash
   TERRAFORM_MODE=docker bash scripts/start-automation-api.sh
   ```
   `TerraformRunner` automatically mounts `terraform/` cleanly for `../../modules/*`, isolates state per namespace (`-state=/state/<namespace>.tfstate`), mounts `devhub-provisioner.kubeconfig` `:ro` via `KUBE_CONFIG_PATH`, and relays loopback K3s API connections safely inside WSL2 Docker Desktop.
4. Run the full Week 6 verification gate (`49/49` checks covering HCL `fmt`/`validate`/`test`, RBAC `auth can-i` bounds, `63` pytest checks, and an isolated live `TERRAFORM_MODE=docker` provision/destroy smoke test on K3s):
   ```bash
   bash scripts/verify-week6.sh
   ```

## 6. Accessing Existing Argo CD & Grafana (`port-forward`)

- **Argo CD UI / CLI:**
  ```bash
  kubectl port-forward svc/argocd-server -n argocd 8081:443
  # In a second terminal:
  argocd login localhost:8081 --username admin --insecure
  ```
- **Shared Grafana (`monitoring` namespace):**
  *(Use local port `3001` instead of `3000` whenever Backstage is running on `:3000`.)*
  ```bash
  kubectl port-forward svc/kube-prometheus-stack-grafana -n monitoring 3001:80
  # Open http://localhost:3001 in your browser
  ```

## 7. Screenshot Checkpoints (`docs/screenshots/`)

Save portfolio screenshots at the end of each milestone in `docs/screenshots/`:

| Milestone | Screenshot File | What to Capture |
|---|---|---|
| **Week 1** | `01-week1-k3s-health.png` | `kubectl get nodes` (`draken Ready`) & `argocd`/`monitoring` pods running |
| **Week 1** | `02-week1-argocd-auth.png` | `argocd account get-user-info` & `argocd app list` |
| **Week 1** | `03-week1-grafana-ui.png` | Shared `monitoring` Grafana loaded via `localhost:3000`/`3001` |
| **Week 1** | `04-week1-postgres-healthy.png` | `docker compose ps` showing `devhub-postgres` healthy |
| **Week 2** | `05-backstage-catalog.png` | DevHub Software Catalog showing `payment-api`, `inventory-api`, `customer-api`, and `devhub-portal` |
| **Week 3** | `05b-backstage-github-oauth.png` | Backstage GitHub OAuth sign-in + custom DevHub homepage |
| **Week 4** | `06-scaffolder-template.png` | Scaffolder `/create` wizard & auto-published GitHub repository |
| **Week 6–7** | `07-terraform-provision.png` | FastAPI job response + Terraform-provisioned K3s namespace/quotas |
| **Week 8–9** | `08-argocd-monitoring.png` | Argo CD synced app + DevHub Grafana dashboard + Backstage K8s tab |

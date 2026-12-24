# DevHub Automation API (`automation-api`)

The **DevHub Automation API** is a FastAPI control-plane service (`http://127.0.0.1:8000`) that validates environment requests with strict Pydantic guardrails, enforces reserved-namespace and ownership policies, serializes operations via OS file locks, persists audit job history in SQLite, and executes Terraform via `dry-run` or non-root ephemeral Docker (`hashicorp/terraform:1.17.2`).

In **Week 5**, the service runs in `TERRAFORM_MODE=dry-run` by default ahead of **Week 6** live Kubernetes HCL modules.

---

## Architecture & Module Layout

```text
automation-api/
├── requirements.txt                # Runtime dependencies (FastAPI, Pydantic Settings, Prometheus client)
├── requirements-dev.txt            # Test & verification dependencies (pytest, httpx, PyYAML)
├── pytest.ini
├── app/
│   ├── main.py                     # FastAPI factory, CORS, /health, /metrics, /favicon.ico, error handlers
│   ├── config.py                   # Typed Settings loaded from repo root `.env`
│   ├── schemas/environments.py     # Pydantic v2 models (`extra="forbid"`, Terraform var mapping)
│   ├── security/guardrails.py      # DNS regex, 10 RESERVED_NAMES, RESOURCE_PROFILES, owner checks
│   ├── services/
│   │   ├── lock_manager.py         # Non-blocking `fcntl.flock` locks (`terraform-global` + `<namespace>`)
│   │   ├── job_store.py            # SQLite audit job & active environment registry
│   │   ├── terraform_runner.py     # Dry-run & non-root `docker run` (`hashicorp/terraform:1.17.2`) wrapper
│   │   └── environment_service.py  # End-to-end provision & teardown orchestration
│   └── routes/environments.py      # `/api/v1/environments` REST router
└── tests/
    ├── test_health.py              # Settings, `/health`, `/metrics`, `/favicon.ico`, 404 JSON
    ├── test_guardrails.py          # Allowlists, reserved names, injection vectors, ownership checks
    ├── test_services.py            # Lock manager, SQLite job store, dry-run & Docker runner tests
    ├── test_routes.py              # HTTP 202/200/401/403/404/409/422 route behavior
    └── test_api_contract.py        # OpenAPI parity with `devhub-system.yaml` & concurrency 409 tests
```

---

## REST Endpoints

| Method | Path | Status Codes | Purpose |
|---|---|---|---|
| `GET` | `/` | `200` | Service identity, docs link (`/docs`), and endpoint index |
| `GET` | `/health` | `200` | Health status, `terraformImage`, `terraformMode`, and uptime |
| `GET` | `/metrics` | `200` | Prometheus text metrics (`http_requests_total`, `http_request_duration_seconds`, process/GC metrics) |
| `GET` | `/favicon.ico` | `204` | Empty response to prevent browser favicon `404` log noise |
| `POST` | `/api/v1/environments` | `202`, `403`, `409`, `422`, `503` | Validate request, acquire serialized locks, record job, and provision environment |
| `GET` | `/api/v1/environments` | `200`, `422` | List provisioning/teardown job records (optional `application`, `environment`, `limit` `1..200`) |
| `GET` | `/api/v1/environments/{job_id}` | `200`, `404` | Retrieve a single job record by `job_id` |
| `DELETE` | `/api/v1/environments/{application}/{environment}` | `200`, `401`, `403`, `404`, `409`, `422`, `503` | Verify `X-DevHub-Owner` header & ownership, lock, and tear down an active environment |

Backstage proxies authenticated UI requests from `/api/proxy/automation-api/...` (with `credentials: require` and `allowedHeaders: [Content-Type, X-DevHub-Owner]`) in [`../backstage/app-config.yaml`](../backstage/app-config.yaml), and the OpenAPI contract is registered in [`../backstage/catalog/devhub-system.yaml`](../backstage/catalog/devhub-system.yaml).

---

## Guardrails & Resource Profiles

- **Application name:** `^[a-z][a-z0-9-]{1,28}[a-z0-9]$` (`3–30` lowercase DNS characters).
- **Reserved namespaces blocked (`422`):** `argocd`, `civicpulse`, `default`, `devhub`, `kube-node-lease`, `kube-public`, `kube-system`, `monitoring`, `postgres`, `traefik`.
- **Allowed environments (`422` otherwise):** `development` (`<application>-dev`) and `testing` (`<application>-testing`). Production is blocked.
- **Owner format & enforcement:** `^(group|user):[a-z0-9-]+/[a-z0-9][a-z0-9._-]*$`. `DELETE` requires matching `X-DevHub-Owner` header (`401` if missing, `403` on owner mismatch); if supplied on `POST`, `X-DevHub-Owner` must also match `payload.owner` (`403` otherwise).
- **Strict schema:** Unknown request body keys are rejected (`ConfigDict(extra="forbid")`), and Terraform runs accept only the 10 allowlisted `-var` keys (`ALLOWED_TF_VAR_KEYS`) with `shell=False` — never raw CLI flags or shell interpolation.

| Profile | CPU Request | Memory Request | CPU Limit | Memory Limit | Max Pods |
|---|---|---|---|---|---|
| `small` | `100m` | `128Mi` | `250m` | `256Mi` | `4` |
| `medium` | `250m` | `256Mi` | `500m` | `512Mi` | `6` |
| `large` | `500m` | `512Mi` | `1000m` | `1Gi` | `10` |

---

## Environment Variables

Configured from repository root `.env` (non-secret defaults in `app/config.py`):

| Variable | Default | Description |
|---|---|---|
| `AUTOMATION_API_HOST` | `127.0.0.1` | Bind host for Uvicorn |
| `AUTOMATION_API_PORT` | `8000` | Listen port (`1024–65535`) |
| `TERRAFORM_IMAGE` | `hashicorp/terraform:1.17.2` | Pinned container image for Docker mode |
| `TERRAFORM_MODE` | `dry-run` | `dry-run` (Week 5) or `docker` (Week 6 live HCL modules) |
| `DEVHUB_LOCK_DIR` | `<tempdir>/devhub-locks` | Directory for `fcntl` lock files |
| `DEVHUB_STATE_DB` | `<tempdir>/devhub-automation-state.db` | SQLite audit log & environment tracking DB |

---

## Local Setup & Testing

```bash
# 1. Create isolated virtualenv (once)
cd /mnt/d/Project/DevHub/internal-developer-platform/automation-api
python3 -m venv .venv
.venv/bin/pip install -r requirements-dev.txt

# 2. Run bytecode check and all 59 pytest checks
.venv/bin/python -m compileall -q app tests
.venv/bin/python -m pytest -v

# 3. Launch local server on http://127.0.0.1:8000 (Swagger UI: /docs)
cd /mnt/d/Project/DevHub/internal-developer-platform
bash scripts/start-automation-api.sh
```

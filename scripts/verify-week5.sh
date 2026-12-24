#!/usr/bin/env bash
# Week 5 acceptance verification for DevHub FastAPI Automation API & Backstage integration.
# Prerequisites:
#   Tab 1: docker compose up -d && bash scripts/start-backstage.sh
#   Tab 2: bash scripts/start-automation-api.sh
# Optional flags:
#   --with-jest   Also run Jest tests for DevHub Portal plugin (`portalPlugin.test.tsx`).

set -euo pipefail

REPO_ROOT="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
PASS=0
FAIL=0
WITH_JEST=false

for arg in "$@"; do
  case "$arg" in
    --with-jest) WITH_JEST=true ;;
    *)
      echo "Unknown option: $arg" >&2
      exit 2
      ;;
  esac
done

check() {
  local label="$1"
  shift
  if "$@" >/dev/null 2>&1; then
    echo "[PASS] $label"
    PASS=$((PASS + 1))
  else
    echo "[FAIL] $label"
    FAIL=$((FAIL + 1))
  fi
}

no_api_gitkeep() {
  test -z "$(find "$REPO_ROOT/automation-api" -name .gitkeep)"
}

check_infra_route() {
  [ "$(curl -sS -o /dev/null -w '%{http_code}' http://localhost:3000/infrastructure 2>/dev/null || echo 000)" = "200" ]
}

check_proxy_unauth_blocked() {
  [ "$(curl -sS -o /dev/null -w '%{http_code}' http://localhost:7007/api/proxy/automation-api/health 2>/dev/null || echo 000)" = "401" ]
}

check_http_status() {
  local expected="$1"
  local method="$2"
  local url="$3"
  shift 3
  local actual
  actual="$(curl -sS -o /dev/null -w '%{http_code}' -X "$method" "$@" "$url" 2>/dev/null || echo 000)"
  [ "$actual" = "$expected" ]
}

echo "=== DevHub Week 5 (FastAPI Automation API) Verification ==="

# 1. File layout & cleanliness
WEEK5_FILES=(
  "scripts/start-automation-api.sh"
  "automation-api/requirements.txt"
  "automation-api/requirements-dev.txt"
  "automation-api/pytest.ini"
  "automation-api/app/__init__.py"
  "automation-api/app/config.py"
  "automation-api/app/main.py"
  "automation-api/app/schemas/__init__.py"
  "automation-api/app/schemas/environments.py"
  "automation-api/app/security/__init__.py"
  "automation-api/app/security/guardrails.py"
  "automation-api/app/services/__init__.py"
  "automation-api/app/services/lock_manager.py"
  "automation-api/app/services/job_store.py"
  "automation-api/app/services/terraform_runner.py"
  "automation-api/app/services/environment_service.py"
  "automation-api/app/routes/__init__.py"
  "automation-api/app/routes/environments.py"
  "automation-api/tests/test_health.py"
  "automation-api/tests/test_guardrails.py"
  "automation-api/tests/test_services.py"
  "automation-api/tests/test_routes.py"
  "automation-api/tests/test_api_contract.py"
)
for rel in "${WEEK5_FILES[@]}"; do
  check "File exists: $rel" test -f "$REPO_ROOT/$rel"
done

check "No leftover .gitkeep placeholders in automation-api/" no_api_gitkeep
check "automation-api/.venv python executable present" test -x "$REPO_ROOT/automation-api/.venv/bin/python"

# 2. Automation API compilation & unit/guardrail/concurrency pytest suite
check "Automation API Python bytecode compiles cleanly" \
  "$REPO_ROOT/automation-api/.venv/bin/python" -m compileall -q "$REPO_ROOT/automation-api/app" "$REPO_ROOT/automation-api/tests"

check "Automation API pytest suite passes (59 tests)" \
  bash -c "cd \"$REPO_ROOT/automation-api\" && .venv/bin/python -m pytest -q"

# 3. Backstage proxy config, Catalog OpenAPI spec, TypeScript & ESLint
check "app-config.yaml configures /automation-api proxy endpoint" python3 - "$REPO_ROOT/backstage/app-config.yaml" <<'PY'
import pathlib, sys, yaml
cfg = yaml.safe_load(pathlib.Path(sys.argv[1]).read_text(encoding="utf-8"))
ep = cfg.get("proxy", {}).get("endpoints", {}).get("/automation-api", {})
assert ep.get("target") == "http://127.0.0.1:8000"
assert ep.get("credentials") == "require"
assert "X-DevHub-Owner" in ep.get("allowedHeaders", [])
PY

check "devhub-system.yaml OpenAPI documents DELETE & job lookup routes" python3 - "$REPO_ROOT/backstage/catalog/devhub-system.yaml" <<'PY'
import pathlib, sys, yaml
docs = list(yaml.safe_load_all(pathlib.Path(sys.argv[1]).read_text(encoding="utf-8")))
api = next(d for d in docs if d and d.get("kind") == "API" and d["metadata"]["name"] == "devhub-automation-rest-api")
spec = yaml.safe_load(api["spec"]["definition"])
paths = spec.get("paths", {})
assert "/api/v1/environments/{job_id}" in paths
assert "delete" in paths.get("/api/v1/environments/{application}/{environment}", {})
PY

check "Backstage config:check passes" \
  bash "$REPO_ROOT/scripts/start-backstage.sh" backstage-cli config:check --config app-config.yaml --config app-config.local.yaml

check "Backstage TypeScript tsc --noEmit passes" \
  bash "$REPO_ROOT/scripts/start-backstage.sh" tsc --noEmit

check "Backstage app ESLint passes" \
  bash "$REPO_ROOT/scripts/start-backstage.sh" workspace app lint

if [ "$WITH_JEST" = true ]; then
  echo "[INFO] Running Portal plugin Jest unit tests (may take ~30-90s on /mnt/d)..."
  check "Backstage portalPlugin Jest tests pass" \
    bash "$REPO_ROOT/scripts/start-backstage.sh" workspace app test src/modules/portal/portalPlugin.test.tsx --watchAll=false --runInBand
fi

# 4. Live Automation API (:8000) & Backstage Proxy (:7007) verification
API_URL="http://127.0.0.1:${AUTOMATION_API_PORT:-8000}"

if curl -fsS "$API_URL/health" 2>/dev/null | jq -e '.status == "ok" and .service == "devhub-automation-api" and .terraformImage == "hashicorp/terraform:1.17.2"' >/dev/null 2>&1; then
  echo "[PASS] Automation API $API_URL/health is ok"
  PASS=$((PASS + 1))
else
  echo "[FAIL] Automation API $API_URL/health unreachable (start via: bash scripts/start-automation-api.sh)"
  FAIL=$((FAIL + 1))
fi

check "Automation API $API_URL/metrics exposes Prometheus metrics" \
  bash -c "curl -fsS \"$API_URL/metrics\" | grep -q 'http_requests_total'"

check "Live POST rejects reserved name 'civicpulse' with HTTP 422" \
  check_http_status "422" "POST" "$API_URL/api/v1/environments" \
  -H "Content-Type: application/json" \
  -d '{"application":"civicpulse","environment":"development","resource_profile":"small","owner":"group:default/backend-developers"}'

check "Live POST rejects blocked env 'production' with HTTP 422" \
  check_http_status "422" "POST" "$API_URL/api/v1/environments" \
  -H "Content-Type: application/json" \
  -d '{"application":"orders-api","environment":"production","resource_profile":"small","owner":"group:default/backend-developers"}'

check "Live DELETE without X-DevHub-Owner returns HTTP 401" \
  check_http_status "401" "DELETE" "$API_URL/api/v1/environments/orders-api/development"

# 5. Live Backstage integration (:7007 proxy & :3000/infrastructure)
if curl -fsS http://localhost:7007/.backstage/health/v1/readiness 2>/dev/null | jq -e '.status == "ok"' >/dev/null 2>&1; then
  echo "[PASS] Backstage :7007 readiness is ok"
  PASS=$((PASS + 1))
else
  echo "[FAIL] Backstage :7007 not ready (start Backstage in Tab 1 first)"
  FAIL=$((FAIL + 1))
fi

check "Frontend route :3000/infrastructure returns HTTP 200" check_infra_route
check "Unauthenticated proxy request /api/proxy/automation-api/health rejected with 401" check_proxy_unauth_blocked

GUEST_TOKEN=$(curl -fsS -H "X-Requested-With: XMLHttpRequest" http://localhost:7007/api/auth/guest/refresh 2>/dev/null | jq -r '.backstageIdentity.token // .token // empty' || true)
if [ -n "$GUEST_TOKEN" ]; then
  if curl -fsS -H "Authorization: Bearer $GUEST_TOKEN" http://localhost:7007/api/proxy/automation-api/health 2>/dev/null | jq -e '.status == "ok" and .service == "devhub-automation-api"' >/dev/null 2>&1; then
    echo "[PASS] Authenticated Backstage proxy reaches Automation API /health"
    PASS=$((PASS + 1))
  else
    echo "[FAIL] Authenticated Backstage proxy failed to reach Automation API /health"
    FAIL=$((FAIL + 1))
  fi
else
  echo "[FAIL] Could not fetch Guest auth token from Backstage :7007"
  FAIL=$((FAIL + 1))
fi

echo "=== Summary: $PASS passed, $FAIL failed ==="
[ "$FAIL" -eq 0 ]

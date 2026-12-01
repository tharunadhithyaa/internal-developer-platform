#!/usr/bin/env bash
# Week 2 / Milestone 1 read-only acceptance verification for DevHub Backstage Portal.
# Prerequisites: Start Backstage in another terminal via `bash scripts/start-backstage.sh`
# Optional flag: `--with-tsc` also runs `tsc --noEmit` (takes ~15-30s and extra RAM).

set -euo pipefail

REPO_ROOT="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
PASS=0
FAIL=0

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

echo "=== DevHub Week 2 (Milestone 1) Verification ==="

# 1. Config, catalog files & secret hygiene
check "backstage/app-config.yaml exists" test -f "$REPO_ROOT/backstage/app-config.yaml"
check "backstage/app-config.local.yaml exists" test -f "$REPO_ROOT/backstage/app-config.local.yaml"
check "backstage/app-config.local.yaml.example exists" test -f "$REPO_ROOT/backstage/app-config.local.yaml.example"
check "app-config.local.yaml is gitignored" git -C "$REPO_ROOT" check-ignore -q backstage/app-config.local.yaml
check "templates/README.md contract exists" test -f "$REPO_ROOT/templates/README.md"

for f in org.yaml devhub-system.yaml sample-apps.yaml; do
  check "Catalog file exists: backstage/catalog/$f" test -f "$REPO_ROOT/backstage/catalog/$f"
done

check "Backstage config:check passes" \
  bash "$REPO_ROOT/scripts/start-backstage.sh" backstage-cli config:check --config app-config.yaml --config app-config.local.yaml

if [ "${1:-}" = "--with-tsc" ]; then
  check "Backstage TypeScript check (tsc --noEmit)" \
    bash "$REPO_ROOT/scripts/start-backstage.sh" tsc --noEmit
fi

# 2. PostgreSQL schemas & persisted catalog rows
if [ "$(docker inspect -f '{{.State.Health.Status}}' devhub-postgres 2>/dev/null || echo missing)" = "healthy" ]; then
  echo "[PASS] devhub-postgres container is healthy"
  PASS=$((PASS + 1))
else
  echo "[FAIL] devhub-postgres container is not healthy"
  FAIL=$((FAIL + 1))
fi

PG_SCHEMAS=$(docker compose --project-directory "$REPO_ROOT" -f "$REPO_ROOT/docker-compose.yml" exec -T postgres \
  sh -c 'PGPASSWORD="$POSTGRES_PASSWORD" psql -h 127.0.0.1 -U "$POSTGRES_USER" -d "$POSTGRES_DB" -tAc "SELECT schema_name FROM information_schema.schemata;"' 2>/dev/null || true)

for schema in backstage_catalog backstage_auth backstage_scaffolder backstage_search; do
  if echo "$PG_SCHEMAS" | grep -qx "$schema"; then
    echo "[PASS] PostgreSQL schema present: $schema"
    PASS=$((PASS + 1))
  else
    echo "[FAIL] Missing PostgreSQL schema: $schema"
    FAIL=$((FAIL + 1))
  fi
done

PG_ENTITIES=$(docker compose --project-directory "$REPO_ROOT" -f "$REPO_ROOT/docker-compose.yml" exec -T postgres \
  sh -c 'PGPASSWORD="$POSTGRES_PASSWORD" psql -h 127.0.0.1 -U "$POSTGRES_USER" -d "$POSTGRES_DB" -tAc "SELECT entity_ref FROM backstage_catalog.refresh_state;"' 2>/dev/null || true)

for ref in \
  "domain:default/internal-developer-platform" \
  "system:default/devhub-platform" \
  "component:default/devhub-portal" \
  "component:default/devhub-automation-api" \
  "component:default/payment-api" \
  "component:default/inventory-api" \
  "component:default/customer-api"; do
  if echo "$PG_ENTITIES" | grep -qx "$ref"; then
    echo "[PASS] Postgres refresh_state has $ref"
    PASS=$((PASS + 1))
  else
    echo "[FAIL] Postgres refresh_state missing $ref"
    FAIL=$((FAIL + 1))
  fi
done

# 3. Live Backstage portal & REST API (requires `bash scripts/start-backstage.sh` running)
if curl -fsS http://localhost:7007/.backstage/health/v1/readiness 2>/dev/null | jq -e '.status == "ok"' >/dev/null 2>&1; then
  echo "[PASS] Backend :7007 readiness is ok"
  PASS=$((PASS + 1))
else
  echo "[FAIL] Backend :7007 not ready (start Backstage in another tab via: bash scripts/start-backstage.sh)"
  FAIL=$((FAIL + 1))
fi

if curl -fsS http://localhost:7007/.backstage/health/v1/liveness 2>/dev/null | jq -e '.status == "ok"' >/dev/null 2>&1; then
  echo "[PASS] Backend :7007 liveness is ok"
  PASS=$((PASS + 1))
else
  echo "[FAIL] Backend :7007 liveness check failed"
  FAIL=$((FAIL + 1))
fi

if [ "$(curl -sS -o /dev/null -w '%{http_code}' http://localhost:3000 2>/dev/null || echo 000)" = "200" ]; then
  echo "[PASS] Frontend :3000 returns HTTP 200"
  PASS=$((PASS + 1))
else
  echo "[FAIL] Frontend :3000 is not returning HTTP 200"
  FAIL=$((FAIL + 1))
fi

GUEST_TOKEN=$(curl -fsS -H "X-Requested-With: XMLHttpRequest" http://localhost:7007/api/auth/guest/refresh 2>/dev/null | jq -r '.backstageIdentity.token // .token // empty' || true)
if [ -n "$GUEST_TOKEN" ]; then
  echo "[PASS] Guest auth token issued by backend"
  PASS=$((PASS + 1))
else
  echo "[FAIL] Could not fetch Guest auth token from :7007/api/auth/guest/refresh"
  FAIL=$((FAIL + 1))
fi

if [ -n "$GUEST_TOKEN" ]; then
  CATALOG_JSON=$(curl -fsS -H "Authorization: Bearer $GUEST_TOKEN" http://localhost:7007/api/catalog/entities 2>/dev/null || echo "[]")
  for app in devhub-portal devhub-automation-api payment-api inventory-api customer-api; do
    if echo "$CATALOG_JSON" | jq -e --arg n "$app" '.[] | select(.kind=="Component" and .metadata.name==$n)' >/dev/null 2>&1; then
      echo "[PASS] Catalog API returns Component:$app"
      PASS=$((PASS + 1))
    else
      echo "[FAIL] Catalog API missing Component:$app"
      FAIL=$((FAIL + 1))
    fi
  done

  PAYMENT_JSON=$(curl -fsS -H "Authorization: Bearer $GUEST_TOKEN" http://localhost:7007/api/catalog/entities/by-name/component/default/payment-api 2>/dev/null || echo "{}")
  if echo "$PAYMENT_JSON" | jq -e '
    .metadata.annotations["github.com/project-slug"] == "tharunadhithyaa/payment-api" and
    .metadata.annotations["backstage.io/kubernetes-id"] == "payment-api" and
    .metadata.annotations["backstage.io/kubernetes-namespace"] == "payment-api-dev"
  ' >/dev/null 2>&1; then
    echo "[PASS] payment-api has required GitHub + Kubernetes annotations"
    PASS=$((PASS + 1))
  else
    echo "[FAIL] payment-api missing required annotations"
    FAIL=$((FAIL + 1))
  fi
fi

echo "=== Summary: $PASS passed, $FAIL failed ==="
[ "$FAIL" -eq 0 ]

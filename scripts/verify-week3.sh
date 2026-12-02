#!/usr/bin/env bash
# DevHub Week 3 Verification Gate:
# Validates GitHub OAuth hygiene, frontend branding & portal routes,
# Backstage config/TypeScript/lint/unit-tests, Postgres health, and live runtime endpoints.

set -uo pipefail

REPO_ROOT="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
PASS=0
FAIL=0

pass() {
  echo "[PASS] $1"
  PASS=$((PASS + 1))
}

fail() {
  echo "[FAIL] $1"
  FAIL=$((FAIL + 1))
}

check() {
  local label="$1"
  shift
  local tmp_log
  tmp_log="$(mktemp)"
  if "$@" >"$tmp_log" 2>&1; then
    pass "$label"
    rm -f "$tmp_log"
  else
    fail "$label"
    echo "  --- last 35 lines of output for: $label ---"
    tail -n 35 "$tmp_log" | sed 's/^/  | /'
    rm -f "$tmp_log"
  fi
}

echo "=== DevHub Week 3 Verification ==="

# 1. Config, secrets & custom source hygiene
check ".env exists in repo root" test -f "$REPO_ROOT/.env"
check ".env is gitignored" git -C "$REPO_ROOT" check-ignore -q .env
check "app-config.local.yaml exists" test -f "$REPO_ROOT/backstage/app-config.local.yaml"
check "app-config.local.yaml is gitignored" git -C "$REPO_ROOT" check-ignore -q backstage/app-config.local.yaml

if python3 - "$REPO_ROOT/.env" <<'PY'
import pathlib, sys
env = {}
for line in pathlib.Path(sys.argv[1]).read_text().splitlines():
    if "=" in line and not line.lstrip().startswith("#"):
        k, v = line.split("=", 1)
        env[k.strip()] = v.strip()
cid = env.get("AUTH_GITHUB_CLIENT_ID", "")
sec = env.get("AUTH_GITHUB_CLIENT_SECRET", "")
ok_cid = len(cid) == 20 and cid.isalnum() and cid.startswith(("Ov23li", "Iv"))
ok_sec = len(sec) >= 32 and not sec.startswith(("CHANGE_ME", "CH"))
sys.exit(0 if (ok_cid and ok_sec) else 1)
PY
then
  pass ".env GitHub OAuth credentials match valid non-placeholder format"
else
  fail ".env GitHub OAuth credentials invalid or placeholder"
fi

check "Backend registers GitHub auth provider" grep -q "plugin-auth-backend-module-github-provider" "$REPO_ROOT/backstage/packages/backend/src/index.ts"
check "Catalog org.yaml defines tharunadhithyaa user" grep -q "name: tharunadhithyaa" "$REPO_ROOT/backstage/catalog/org.yaml"
if grep -A2 "page:home:" "$REPO_ROOT/backstage/app-config.yaml" | grep -q "path: /$"; then
  pass "app-config.yaml mounts page:home at /"
else
  fail "app-config.yaml mounts page:home at /"
fi

if grep -A2 "page:catalog:" "$REPO_ROOT/backstage/app-config.yaml" | grep -q "path: /catalog$"; then
  pass "app-config.yaml mounts page:catalog at /catalog"
else
  fail "app-config.yaml mounts page:catalog at /catalog"
fi

for f in \
  "backstage/packages/app/src/modules/auth/signInPage.tsx" \
  "backstage/packages/app/src/modules/home/homeModule.tsx" \
  "backstage/packages/app/src/modules/nav/icons.tsx" \
  "backstage/packages/app/src/modules/nav/LogoFull.tsx" \
  "backstage/packages/app/src/modules/nav/LogoIcon.tsx" \
  "backstage/packages/app/src/modules/portal/portalPlugin.tsx"
do
  check "Custom Week 3 file exists: $f" test -f "$REPO_ROOT/$f"
done

# 2. Config validation, TypeScript, ESLint & Jest unit tests
echo "[INFO] Running config:check, tsc, eslint, and Jest unit tests (Jest may take ~3-5 min on /mnt/d)..."
check "Backstage config:check passes" bash "$REPO_ROOT/scripts/start-backstage.sh" backstage-cli config:check --config app-config.yaml --config app-config.local.yaml
check "TypeScript tsc --noEmit passes" bash "$REPO_ROOT/scripts/start-backstage.sh" tsc --noEmit
check "Frontend workspace app lint passes" bash "$REPO_ROOT/scripts/start-backstage.sh" workspace app lint
check "Frontend workspace app Jest tests pass" bash "$REPO_ROOT/scripts/start-backstage.sh" workspace app test --watchAll=false --runInBand

# 3. PostgreSQL & live Backstage runtime checks
PG_HEALTH="$(docker inspect --format '{{.State.Health.Status}}' devhub-postgres 2>/dev/null || echo 'missing')"
if [ "$PG_HEALTH" = "healthy" ]; then
  pass "devhub-postgres container is healthy"
else
  fail "devhub-postgres container is healthy (got: $PG_HEALTH)"
fi

if curl -fsS http://localhost:7007/.backstage/health/v1/readiness 2>/dev/null | grep -q '"ok"'; then
  pass "Backend :7007 readiness is ok"
else
  fail "Backend :7007 readiness is ok (start Backstage in Tab 1 first)"
fi

REFRESH_CODE="$(curl -s -o /dev/null -w "%{http_code}" -H "X-Requested-With: XMLHttpRequest" http://localhost:7007/api/auth/github/refresh || true)"
if [ "$REFRESH_CODE" = "400" ] || [ "$REFRESH_CODE" = "401" ] || [ "$REFRESH_CODE" = "200" ]; then
  pass "Backend :7007 /api/auth/github/refresh reachable (HTTP $REFRESH_CODE)"
else
  fail "Backend :7007 /api/auth/github/refresh reachable (HTTP $REFRESH_CODE)"
fi

if python3 - "$REPO_ROOT/.env" <<'PY'
import pathlib, sys, urllib.request, urllib.parse
env = dict(l.split("=", 1) for l in pathlib.Path(sys.argv[1]).read_text().splitlines() if "=" in l and not l.lstrip().startswith("#"))
cid = env.get("AUTH_GITHUB_CLIENT_ID", "").strip()
class NoRedir(urllib.request.HTTPRedirectHandler):
    def redirect_request(self, *a): return None
try:
    urllib.request.build_opener(NoRedir).open("http://localhost:7007/api/auth/github/start?env=development&scope=read:user&origin=http://localhost:3000", timeout=5)
    sys.exit(1)
except urllib.error.HTTPError as e:
    loc = e.headers.get("Location", "")
    p = urllib.parse.urlparse(loc)
    live_cid = urllib.parse.parse_qs(p.query).get("client_id", [""])[0]
    ok = e.code == 302 and p.netloc == "github.com" and p.path == "/login/oauth/authorize" and live_cid == cid
    sys.exit(0 if ok else 1)
except Exception:
    sys.exit(1)
PY
then
  pass "Backend /api/auth/github/start redirects cleanly with .env client_id"
else
  fail "Backend /api/auth/github/start redirect mismatch"
fi

for route in "/" "/catalog" "/create" "/docs" "/infrastructure" "/deployments" "/monitoring"; do
  code="$(curl -s -o /dev/null -w "%{http_code}" "http://localhost:3000${route}" || true)"
  if [ "$code" = "200" ]; then
    pass "Frontend route :3000${route} returns HTTP 200"
  else
    fail "Frontend route :3000${route} returns HTTP 200 (got HTTP $code)"
  fi
done

TOKEN="$(curl -fsS -H "X-Requested-With: XMLHttpRequest" http://localhost:7007/api/auth/guest/refresh 2>/dev/null | jq -r '.backstageIdentity.token // .token // empty' || true)"
if [ -n "$TOKEN" ]; then
  ENTITIES_JSON="$(curl -fsS -H "Authorization: Bearer $TOKEN" http://localhost:7007/api/catalog/entities 2>/dev/null || echo '[]')"
  if echo "$ENTITIES_JSON" | jq -e 'any(.[]; .kind == "User" and .metadata.name == "tharunadhithyaa")' >/dev/null 2>&1; then
    pass "Catalog API contains user:default/tharunadhithyaa"
  else
    fail "Catalog API contains user:default/tharunadhithyaa"
  fi
  if echo "$ENTITIES_JSON" | jq -e 'any(.[]; .kind == "Component" and .metadata.name == "backstage")' >/dev/null 2>&1; then
    fail "Catalog API still has leftover component:default/backstage"
  else
    pass "Catalog API has no leftover component:default/backstage"
  fi
else
  fail "Could not obtain guest token to inspect Catalog API"
fi

echo "=== Summary: $PASS passed, $FAIL failed ==="
[ "$FAIL" -eq 0 ]

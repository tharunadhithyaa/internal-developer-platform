#!/usr/bin/env bash
# Week 4 acceptance verification for DevHub Golden-Path Software Templates & Scaffolder.
# Prerequisites: Start Postgres + Backstage in Tab 1 (`bash scripts/start-backstage.sh`).
# Optional flags:
#   --with-smoke   Also render both templates into /tmp and execute live npm test + pytest in python:3.12-slim.
#   --with-tsc     Also run TypeScript `tsc --noEmit` across Backstage packages.

set -euo pipefail

REPO_ROOT="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
PASS=0
FAIL=0
WITH_SMOKE=false
WITH_TSC=false

for arg in "$@"; do
  case "$arg" in
    --with-smoke) WITH_SMOKE=true ;;
    --with-tsc) WITH_TSC=true ;;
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

no_gitkeep_files() {
  test -z "$(find "$REPO_ROOT/templates/nodejs-template" "$REPO_ROOT/templates/python-template" -name .gitkeep)"
}

check_create_route() {
  [ "$(curl -sS -o /dev/null -w '%{http_code}' http://localhost:3000/create 2>/dev/null || echo 000)" = "200" ]
}

render_skeleton() {
  local tpl_dir="$1"
  local out_dir="$2"
  local svc_name="$3"
  local lang="$4"
  local tpl_ext="$5"

  node - "$REPO_ROOT" "$tpl_dir" "$out_dir" "$svc_name" "$lang" "$tpl_ext" <<'NODE'
const path = require("node:path");
const { pathToFileURL } = require("node:url");
const [repoRoot, tplDir, outDir, svcName, lang, tplExt] = process.argv.slice(2);
const { createTemplateActionHandler } = require(
  path.join(
    repoRoot,
    "backstage/node_modules/@backstage/plugin-scaffolder-backend/dist/scaffolder/actions/builtin/fetch/templateActionHandler.cjs.js",
  ),
);
const tplPath = path.join(repoRoot, tplDir, "template.yaml");
const input = {
  url: "./content",
  trimBlocks: true,
  lstripBlocks: true,
  values: {
    name: svcName,
    description: `Week 4 verification ${lang} microservice.`,
    language: lang,
    owner: "group:default/backend-developers",
    environment: "development",
    kubernetesNamespace: `${svcName}-dev`,
    databaseRequired: true,
    monitoringEnabled: true,
    repoSlug: `tharunadhithyaa/${svcName}`,
  },
};
if (tplExt === "true") {
  input.templateFileExtension = true;
}

createTemplateActionHandler({
  ctx: {
    workspacePath: outDir,
    templateInfo: { baseUrl: pathToFileURL(tplPath).href },
    logger: { info() {}, warn() {}, error(m) { throw new Error(m); }, debug() {}, child() { return this; } },
    input,
  },
  resolveTemplate: async () => path.join(repoRoot, tplDir, "content"),
}).catch((err) => {
  console.error(err);
  process.exit(1);
});
NODE
}

smoke_test_nodejs() {
  local smoke_dir rc=0
  smoke_dir="$(mktemp -d /tmp/devhub-w4-node-XXXXXX)"
  (
    set -euo pipefail
    render_skeleton "templates/nodejs-template" "$smoke_dir" "smoke-node-api" "nodejs" "false"
    cd "$smoke_dir"
    npm install --no-audit --no-fund
    npm run check
    npm test
  ) || rc=$?
  rm -rf "$smoke_dir"
  return "$rc"
}

smoke_test_python() {
  local smoke_dir rc=0
  smoke_dir="$(mktemp -d /tmp/devhub-w4-py-XXXXXX)"
  (
    set -euo pipefail
    render_skeleton "templates/python-template" "$smoke_dir" "smoke-py-api" "python" "true"
    docker run --rm -v "$smoke_dir:/app" -w /app -e PYTHONDONTWRITEBYTECODE=1 python:3.12-slim \
      sh -c "pip install --no-cache-dir -q -r requirements-dev.txt && python -m compileall -q src tests && python -m pytest -o cache_dir=/tmp/.pytest_cache -v"
  ) || rc=$?
  rm -rf "$smoke_dir"
  return "$rc"
}

echo "=== DevHub Week 4 (Golden-Path Templates) Verification ==="

# 1. Secret hygiene, Scaffolder configuration & validator presence
check ".env exists in repo root" test -f "$REPO_ROOT/.env"
check ".env is gitignored" git -C "$REPO_ROOT" check-ignore -q .env
check "GITHUB_TOKEN valid via GitHub API (repo + workflow scopes)" python3 - "$REPO_ROOT/.env" <<'PY'
import json, pathlib, sys, urllib.request
env_text = pathlib.Path(sys.argv[1]).read_text(encoding="utf-8")
vals = dict(line.split("=", 1) for line in env_text.splitlines() if "=" in line and not line.lstrip().startswith("#"))
tok = vals.get("GITHUB_TOKEN", "").strip().strip('"').strip("'")
assert tok and not tok.startswith("replace_with"), "Missing or placeholder GITHUB_TOKEN"
req = urllib.request.Request(
    "https://api.github.com/user",
    headers={"Authorization": f"Bearer {tok}", "Accept": "application/vnd.github+json"},
)
with urllib.request.urlopen(req, timeout=10) as resp:
    assert resp.status == 200
    data = json.loads(resp.read().decode())
    assert data.get("login") == "tharunadhithyaa"
    scopes = {s.strip() for s in (resp.headers.get("x-oauth-scopes") or "").split(",") if s.strip()}
    assert "repo" in scopes and "workflow" in scopes, f"Insufficient scopes: {scopes}"
PY

check "app-config.yaml configures scaffolder defaults & registers both Week 4 templates" python3 - "$REPO_ROOT/backstage/app-config.yaml" <<'PY'
import pathlib, sys, yaml
cfg = yaml.safe_load(pathlib.Path(sys.argv[1]).read_text(encoding="utf-8"))
assert "defaultAuthor" in cfg.get("scaffolder", {}), "Missing scaffolder.defaultAuthor"
assert "defaultCommitMessage" in cfg.get("scaffolder", {}), "Missing scaffolder.defaultCommitMessage"
rules = cfg.get("catalog", {}).get("rules", [])
assert any("Template" in r.get("allow", []) for r in rules), "Template kind not allowed in catalog.rules"
targets = [loc.get("target") for loc in cfg.get("catalog", {}).get("locations", [])]
assert "../../../templates/nodejs-template/template.yaml" in targets
assert "../../../templates/python-template/template.yaml" in targets
assert "../../examples/template/template.yaml" not in targets
PY

check "scripts/validate-templates.mjs exists" test -f "$REPO_ROOT/scripts/validate-templates.mjs"

# 2. Required template & skeleton files
NODE_FILES=(
  "template.yaml"
  "content/.dockerignore"
  "content/.gitignore"
  "content/Dockerfile"
  "content/README.md"
  "content/catalog-info.yaml"
  "content/package.json"
  "content/.github/workflows/ci.yaml"
  "content/kubernetes/deployment.yaml"
  "content/kubernetes/service.yaml"
  "content/src/server.js"
  "content/tests/server.test.js"
)
for rel in "${NODE_FILES[@]}"; do
  check "Node.js template file exists: templates/nodejs-template/$rel" test -f "$REPO_ROOT/templates/nodejs-template/$rel"
done

PY_FILES=(
  "template.yaml"
  "content/.dockerignore"
  "content/.gitignore"
  "content/Dockerfile"
  "content/pytest.ini"
  "content/requirements-dev.txt"
  "content/README.md.njk"
  "content/catalog-info.yaml.njk"
  "content/requirements.txt.njk"
  "content/.github/workflows/ci.yaml.njk"
  "content/kubernetes/deployment.yaml.njk"
  "content/kubernetes/service.yaml.njk"
  "content/src/__init__.py.njk"
  "content/src/main.py.njk"
  "content/tests/__init__.py.njk"
  "content/tests/test_main.py.njk"
)
for rel in "${PY_FILES[@]}"; do
  check "Python template file exists: templates/python-template/$rel" test -f "$REPO_ROOT/templates/python-template/$rel"
done

check "No leftover .gitkeep placeholders in templates/nodejs-template or python-template" no_gitkeep_files

# 3. Backstage config:check + automated guardrail & dry-render validation
check "Backstage config:check passes" \
  bash "$REPO_ROOT/scripts/start-backstage.sh" backstage-cli config:check --config app-config.yaml --config app-config.local.yaml

check "Template v1beta3 schema, dual AJV/jsonschema guardrails & dry-render pass" \
  node "$REPO_ROOT/scripts/validate-templates.mjs"

if [ "$WITH_TSC" = true ]; then
  check "Backstage TypeScript check (tsc --noEmit) passes" \
    bash "$REPO_ROOT/scripts/start-backstage.sh" tsc --noEmit
fi

# 4. Optional live runtime smoke tests for rendered skeletons
if [ "$WITH_SMOKE" = true ]; then
  echo "[INFO] Running live Node.js npm test and containerized Python pytest smoke tests..."
  check "Rendered Node.js skeleton passes npm test (4/4)" smoke_test_nodejs
  check "Rendered Python skeleton passes pytest (4/4) inside python:3.12-slim" smoke_test_python
fi

# 5. Live PostgreSQL + Backstage Catalog & Scaffolder API verification
if [ "$(docker inspect -f '{{.State.Health.Status}}' devhub-postgres 2>/dev/null || echo missing)" = "healthy" ]; then
  echo "[PASS] devhub-postgres container is healthy"
  PASS=$((PASS + 1))
else
  echo "[FAIL] devhub-postgres container is not healthy"
  FAIL=$((FAIL + 1))
fi

PG_SCHEMAS=$(docker compose --project-directory "$REPO_ROOT" -f "$REPO_ROOT/docker-compose.yml" exec -T postgres \
  sh -c 'PGPASSWORD="$POSTGRES_PASSWORD" psql -h 127.0.0.1 -U "$POSTGRES_USER" -d "$POSTGRES_DB" -tAc "SELECT schema_name FROM information_schema.schemata;"' 2>/dev/null || true)
if echo "$PG_SCHEMAS" | grep -qx "backstage_scaffolder"; then
  echo "[PASS] PostgreSQL schema present: backstage_scaffolder"
  PASS=$((PASS + 1))
else
  echo "[FAIL] Missing PostgreSQL schema: backstage_scaffolder"
  FAIL=$((FAIL + 1))
fi

if curl -fsS http://localhost:7007/.backstage/health/v1/readiness 2>/dev/null | jq -e '.status == "ok"' >/dev/null 2>&1; then
  echo "[PASS] Backend :7007 readiness is ok"
  PASS=$((PASS + 1))
else
  echo "[FAIL] Backend :7007 not ready (start Backstage in Tab 1 first)"
  FAIL=$((FAIL + 1))
fi

check "Frontend route :3000/create returns HTTP 200" check_create_route

GUEST_TOKEN=$(curl -fsS -H "X-Requested-With: XMLHttpRequest" http://localhost:7007/api/auth/guest/refresh 2>/dev/null | jq -r '.backstageIdentity.token // .token // empty' || true)
if [ -n "$GUEST_TOKEN" ]; then
  TEMPLATES_JSON=$(curl -fsS -H "Authorization: Bearer $GUEST_TOKEN" "http://localhost:7007/api/catalog/entities?filter=kind=template" 2>/dev/null || echo "[]")
  for tpl in nodejs-express-microservice python-fastapi-microservice; do
    if echo "$TEMPLATES_JSON" | jq -e --arg n "$tpl" '.[] | select(.kind=="Template" and .metadata.name==$n)' >/dev/null 2>&1; then
      echo "[PASS] Live Catalog API exposes Template:$tpl"
      PASS=$((PASS + 1))
    else
      echo "[FAIL] Live Catalog API missing Template:$tpl"
      FAIL=$((FAIL + 1))
    fi
  done

  if echo "$TEMPLATES_JSON" | jq -e '.[] | select(.metadata.name=="example-nodejs-template")' >/dev/null 2>&1; then
    echo "[FAIL] Stale example-nodejs-template still present in Catalog API"
    FAIL=$((FAIL + 1))
  else
    echo "[PASS] Stale example-nodejs-template not present in Catalog API"
    PASS=$((PASS + 1))
  fi

  ACTIONS_JSON=$(curl -fsS -H "Authorization: Bearer $GUEST_TOKEN" "http://localhost:7007/api/scaffolder/v2/actions" 2>/dev/null || echo "[]")
  for act in fetch:template publish:github catalog:register notification:send; do
    if echo "$ACTIONS_JSON" | jq -e --arg a "$act" '.[] | select(.id==$a)' >/dev/null 2>&1; then
      echo "[PASS] Live Scaffolder action registered: $act"
      PASS=$((PASS + 1))
    else
      echo "[FAIL] Live Scaffolder action missing: $act"
      FAIL=$((FAIL + 1))
    fi
  done
else
  echo "[FAIL] Could not fetch auth token for live Catalog/Scaffolder checks (start Backstage in Tab 1 first)"
  FAIL=$((FAIL + 1))
fi

if [ -f "$REPO_ROOT/docs/screenshots/06-scaffolder-template.png" ]; then
  echo "[INFO] Screenshot present: docs/screenshots/06-scaffolder-template.png"
else
  echo "[INFO] Optional screenshot not yet saved: docs/screenshots/06-scaffolder-template.png"
fi

echo "=== Summary: $PASS passed, $FAIL failed ==="
[ "$FAIL" -eq 0 ]

#!/usr/bin/env bash
# Week 1 read-only environment verification gate for DevHub.
# Safe to re-run at any time: inspects tools, GitHub remotes, Postgres, and K3s without mutating state.

set -euo pipefail

REPO_ROOT="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
GITOPS_ROOT="$(cd "$REPO_ROOT/../devhub-gitops-config" && pwd)"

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

echo "=== DevHub Week 1 Verification ==="

# 1. Core CLI tools
for cmd in git gh node yarn python3 pip3 gcc make jq docker kubectl terraform helm argocd; do
  check "CLI installed: $cmd" command -v "$cmd"
done

# 2. Python venv + pip capability (verifies python3.14-venv / ensurepip works)
TMP_VENV="/tmp/devhub-week1-venv-$$"
if python3 -m venv "$TMP_VENV" >/dev/null 2>&1 && "$TMP_VENV/bin/pip" --version >/dev/null 2>&1; then
  echo "[PASS] Python venv + pip works"
  PASS=$((PASS + 1))
else
  echo "[FAIL] Python venv + pip failed"
  FAIL=$((FAIL + 1))
fi
rm -rf "$TMP_VENV"

# 3. GitHub auth and both repository remotes
check "GitHub CLI authenticated" gh auth status
check "Repo 1 remote origin configured" git -C "$REPO_ROOT" remote get-url origin
check "Repo 2 remote origin configured" git -C "$GITOPS_ROOT" remote get-url origin

# 4. Secret hygiene (.env exists, ignored by Git, password customized)
check ".env file exists locally" test -f "$REPO_ROOT/.env"
check ".env is ignored by .gitignore" git -C "$REPO_ROOT" check-ignore -q .env
if [ -f "$REPO_ROOT/.env" ] \
  && grep -q "^POSTGRES_PASSWORD=.\+" "$REPO_ROOT/.env" \
  && ! grep -q "^POSTGRES_PASSWORD=CHANGE_ME" "$REPO_ROOT/.env"; then
  echo "[PASS] POSTGRES_PASSWORD customized in .env"
  PASS=$((PASS + 1))
else
  echo "[FAIL] POSTGRES_PASSWORD in .env is missing or still uses CHANGE_ME placeholder"
  FAIL=$((FAIL + 1))
fi

# 5. Docker + pinned Terraform image + PostgreSQL 18 container
check "Docker daemon reachable" docker info
check "Terraform 1.17.2 image available" docker image inspect hashicorp/terraform:1.17.2
if [ "$(docker inspect -f '{{.State.Health.Status}}' devhub-postgres 2>/dev/null || echo missing)" = "healthy" ]; then
  echo "[PASS] devhub-postgres container is healthy"
  PASS=$((PASS + 1))
else
  echo "[FAIL] devhub-postgres container is not healthy"
  FAIL=$((FAIL + 1))
fi

if docker compose --project-directory "$REPO_ROOT" -f "$REPO_ROOT/docker-compose.yml" exec -T postgres \
  sh -c 'PGPASSWORD="$POSTGRES_PASSWORD" psql -h 127.0.0.1 -U "$POSTGRES_USER" -d "$POSTGRES_DB" -tAc "SELECT 1;"' 2>/dev/null | grep -qx "1"; then
  echo "[PASS] PostgreSQL accepts authenticated TCP query"
  PASS=$((PASS + 1))
else
  echo "[FAIL] PostgreSQL authenticated TCP query failed"
  FAIL=$((FAIL + 1))
fi

# 6. K3s readiness & /Docker/host safeguard
# Docker Desktop periodically re-mounts /Docker/host (whose Windows username space creates 7 fields),
# which is safe once K3s is running because 10-umount-docker-host.conf unmounts it before K3s starts.
if [ -z "$(awk 'NF != 6 && $2 != "/Docker/host" {print $0}' /proc/mounts)" ] \
  && grep -qs "umount.*/Docker/host" /etc/systemd/system/k3s.service.d/10-umount-docker-host.conf; then
  echo "[PASS] /proc/mounts has no unguarded non-6-column entries"
  PASS=$((PASS + 1))
else
  echo "[FAIL] /proc/mounts contains unguarded non-6-column entries"
  FAIL=$((FAIL + 1))
fi

check "k3s systemd drop-in exists" test -f /etc/systemd/system/k3s.service.d/10-umount-docker-host.conf

if [ "$(kubectl get node draken -o jsonpath='{.status.conditions[?(@.type=="Ready")].status}' 2>/dev/null || echo Unknown)" = "True" ]; then
  echo "[PASS] K3s node draken is Ready"
  PASS=$((PASS + 1))
else
  echo "[FAIL] K3s node draken is not Ready"
  FAIL=$((FAIL + 1))
fi

echo "=== Summary: $PASS passed, $FAIL failed ==="
[ "$FAIL" -eq 0 ]

#!/usr/bin/env bash
# Loads DevHub's root `.env`, checks automation-api/.venv and target port,
# and launches the FastAPI Automation API server on 127.0.0.1:8000.

set -euo pipefail

REPO_ROOT="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
ENV_FILE="$REPO_ROOT/.env"
API_DIR="$REPO_ROOT/automation-api"
VENV_PY="$API_DIR/.venv/bin/python"

if [ -f "$ENV_FILE" ]; then
  set -a
  # shellcheck disable=SC1090
  source <(tr -d '\r' < "$ENV_FILE")
  set +a
fi

if [ ! -x "$VENV_PY" ]; then
  echo "ERROR: Missing $VENV_PY" >&2
  echo "Create it first: cd \"$API_DIR\" && python3 -m venv .venv && .venv/bin/pip install -r requirements-dev.txt" >&2
  exit 1
fi

API_HOST="${AUTOMATION_API_HOST:-127.0.0.1}"
API_PORT="${AUTOMATION_API_PORT:-8000}"

if python3 - "$API_HOST" "$API_PORT" <<'PY'
import socket, sys
host, port = sys.argv[1], int(sys.argv[2])
try:
    with socket.create_connection((host, port), timeout=0.5):
        print(f"ERROR: Port {host}:{port} is already in use.", file=sys.stderr)
        sys.exit(0)
except OSError:
    sys.exit(1)
PY
then
  echo "Stop existing Automation API process on $API_HOST:$API_PORT first." >&2
  exit 1
fi

echo "[devhub] Starting FastAPI Automation API on http://$API_HOST:$API_PORT (mode=${TERRAFORM_MODE:-dry-run})..."
cd "$API_DIR"
exec "$VENV_PY" -m uvicorn app.main:app --host "$API_HOST" --port "$API_PORT"

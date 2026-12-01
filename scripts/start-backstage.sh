#!/usr/bin/env bash
# Loads DevHub's root `.env`, unsets unconfigured `CHANGE_ME*` placeholders,
# verifies PostgreSQL connectivity and free ports before launching Backstage,
# and applies a safe Node heap limit for 16 GB RAM hosts.

set -euo pipefail

REPO_ROOT="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
ENV_FILE="$REPO_ROOT/.env"

if [ ! -f "$ENV_FILE" ]; then
  echo "ERROR: Missing $ENV_FILE (copy .env.example to .env first)" >&2
  exit 1
fi

# Strip Windows CRLF (\r) so editing `.env` in Windows editors never corrupts env values
set -a
# shellcheck disable=SC1090
source <(tr -d '\r' < "$ENV_FILE")
set +a

# Avoid sending placeholder values to external APIs before setup
for var in GITHUB_TOKEN AUTH_GITHUB_CLIENT_ID AUTH_GITHUB_CLIENT_SECRET; do
  val="${!var:-}"
  if [[ "$val" == CHANGE_ME* ]]; then
    unset "$var"
  fi
done

export NODE_OPTIONS="${NODE_OPTIONS:---max-old-space-size=3072}"

if [ "$#" -eq 0 ]; then
  PG_HOST="${POSTGRES_HOST:-127.0.0.1}"
  PG_PORT="${POSTGRES_PORT:-5432}"

  # Fail fast if PostgreSQL is down so frontend :3000 never boots orphaned without backend :7007
  if ! python3 - "$PG_HOST" "$PG_PORT" <<'PY'
import socket, sys
host, port = sys.argv[1], int(sys.argv[2])
try:
    with socket.create_connection((host, port), timeout=2):
        pass
except OSError:
    sys.exit(1)
PY
  then
    echo "ERROR: PostgreSQL is not reachable at $PG_HOST:$PG_PORT." >&2
    echo "Backend :7007 requires Postgres. Run: docker compose -f \"$REPO_ROOT/docker-compose.yml\" up -d" >&2
    exit 1
  fi

  # Prevent half-started port conflicts where an old :3000 or :7007 process blocks clean startup
  if python3 - <<'PY'
import socket, sys
for port in (3000, 7007):
    try:
        with socket.create_connection(("127.0.0.1", port), timeout=0.5):
            print(f"ERROR: Port {port} is already in use.", file=sys.stderr)
            sys.exit(0)
    except OSError:
        pass
sys.exit(1)
PY
  then
    echo "Stop existing DevHub Backstage processes first (Ctrl+C in running terminal, or: pkill -f 'internal-developer-platform/backstage' || true)." >&2
    exit 1
  fi

  echo "[devhub] PostgreSQL reachable at $PG_HOST:$PG_PORT — starting Backstage (:3000 + :7007)..."
  echo "[devhub] Frontend :3000 compiles first; wait ~60s until http://localhost:7007/.backstage/health/v1/readiness returns {\"status\":\"ok\"} before signing in."
  exec yarn --cwd "$REPO_ROOT/backstage" start
else
  exec yarn --cwd "$REPO_ROOT/backstage" "$@"
fi

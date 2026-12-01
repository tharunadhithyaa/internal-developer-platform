#!/usr/bin/env bash
# Loads DevHub's root `.env`, unsets unconfigured `CHANGE_ME*` placeholders,
# applies a safe Node heap limit for 16 GB RAM hosts, and runs Backstage Yarn commands.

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

# Avoid sending placeholder values to external APIs before Week 3/5 setup
for var in GITHUB_TOKEN AUTH_GITHUB_CLIENT_ID AUTH_GITHUB_CLIENT_SECRET; do
  val="${!var:-}"
  if [[ "$val" == CHANGE_ME* ]]; then
    unset "$var"
  fi
done

export NODE_OPTIONS="${NODE_OPTIONS:---max-old-space-size=3072}"

if [ "$#" -eq 0 ]; then
  exec yarn --cwd "$REPO_ROOT/backstage" start
else
  exec yarn --cwd "$REPO_ROOT/backstage" "$@"
fi

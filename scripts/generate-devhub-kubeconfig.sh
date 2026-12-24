#!/usr/bin/env bash
# Generates a scoped, short-lived kubeconfig for DevHub's least-privilege Kubernetes
# ServiceAccounts (`devhub-provisioner` or `devhub-k8s-viewer`) without copying cluster-admin
# credentials or printing tokens to stdout.

set -euo pipefail

REPO_ROOT="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
SA_NAME="devhub-provisioner"
NAMESPACE="devhub"
DURATION="24h"
SERVER_URL=""
OUT_FILE=""

usage() {
  cat <<'EOF'
Usage: bash scripts/generate-devhub-kubeconfig.sh [options]

Options:
  --viewer            Generate kubeconfig for read-only devhub-k8s-viewer instead of devhub-provisioner
  --duration <dur>    Bound ServiceAccount token TTL (default: 24h)
  --server <url>      Override API server URL in generated kubeconfig
  --output <path>     Output kubeconfig path (default: <repo>/<sa>.kubeconfig, gitignored by *kubeconfig*)
  -h, --help          Show this help message
EOF
}

while [ "$#" -gt 0 ]; do
  case "$1" in
    --viewer)
      SA_NAME="devhub-k8s-viewer"
      shift
      ;;
    --duration)
      DURATION="${2:?Missing duration argument}"
      shift 2
      ;;
    --server)
      SERVER_URL="${2:?Missing server URL}"
      shift 2
      ;;
    --output)
      OUT_FILE="${2:?Missing output path}"
      shift 2
      ;;
    -h|--help)
      usage
      exit 0
      ;;
    *)
      echo "Unknown option: $1" >&2
      usage >&2
      exit 2
      ;;
  esac
done

if [ -z "$OUT_FILE" ]; then
  OUT_FILE="$REPO_ROOT/${SA_NAME}.kubeconfig"
fi

if ! kubectl get serviceaccount "$SA_NAME" -n "$NAMESPACE" >/dev/null 2>&1; then
  echo "ERROR: ServiceAccount $NAMESPACE/$SA_NAME not found. Run: kubectl apply -f kubernetes/rbac/" >&2
  exit 1
fi

CA_DATA="$(kubectl config view --raw --minify -o jsonpath='{.clusters[0].cluster.certificate-authority-data}')"
if [ -z "$CA_DATA" ]; then
  CA_FILE="$(kubectl config view --raw --minify -o jsonpath='{.clusters[0].cluster.certificate-authority}')"
  if [ -n "$CA_FILE" ] && [ -f "$CA_FILE" ]; then
    CA_DATA="$(base64 -w0 < "$CA_FILE")"
  fi
fi

if [ -z "$CA_DATA" ]; then
  echo "ERROR: Could not resolve Kubernetes cluster certificate-authority-data from current kubeconfig context." >&2
  exit 1
fi

if [ -z "$SERVER_URL" ]; then
  SERVER_URL="$(kubectl config view --raw --minify -o jsonpath='{.clusters[0].cluster.server}')"
fi

TOKEN="$(kubectl create token "$SA_NAME" -n "$NAMESPACE" --duration="$DURATION")"

mkdir -p "$(dirname "$OUT_FILE")"
(
  umask 077
  cat > "$OUT_FILE" <<EOF
apiVersion: v1
kind: Config
clusters:
  - name: devhub-k3s
    cluster:
      certificate-authority-data: ${CA_DATA}
      server: ${SERVER_URL}
contexts:
  - name: ${SA_NAME}@devhub-k3s
    context:
      cluster: devhub-k3s
      namespace: ${NAMESPACE}
      user: ${SA_NAME}
current-context: ${SA_NAME}@devhub-k3s
users:
  - name: ${SA_NAME}
    user:
      token: ${TOKEN}
EOF
)
chmod 600 "$OUT_FILE"

echo "[devhub] Wrote scoped kubeconfig for $NAMESPACE/$SA_NAME (TTL=$DURATION) to $OUT_FILE"

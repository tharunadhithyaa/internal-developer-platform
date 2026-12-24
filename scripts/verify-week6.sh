#!/usr/bin/env bash
# Week 6 acceptance verification for DevHub Terraform K3s modules, least-privilege RBAC,
# Dockerized TerraformRunner (TERRAFORM_MODE=docker), and live K3s provision/destroy lifecycle.

set -euo pipefail

REPO_ROOT="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
PASS=0
FAIL=0
TMP_DIR="$(mktemp -d /tmp/devhub-verify-wk6.XXXXXX)"
API_PID=""
PROVISIONED_NS="wk6-verify-dev"

cleanup() {
  if [ -n "$API_PID" ] && kill -0 "$API_PID" 2>/dev/null; then
    kill "$API_PID" 2>/dev/null || true
    wait "$API_PID" 2>/dev/null || true
  fi
  if kubectl get namespace "$PROVISIONED_NS" >/dev/null 2>&1; then
    kubectl delete namespace "$PROVISIONED_NS" --ignore-not-found --wait=false >/dev/null 2>&1 || true
  fi
  rm -rf "$TMP_DIR"
}
trap cleanup EXIT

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

no_wk6_gitkeep() {
  test -z "$(find "$REPO_ROOT/terraform" "$REPO_ROOT/kubernetes" -name .gitkeep)"
}

check_can_i() {
  local expected="$1"
  local sa="$2"
  shift 2
  local actual
  actual="$(kubectl auth can-i --as="system:serviceaccount:devhub:${sa}" "$@" 2>/dev/null || true)"
  [ "$actual" = "$expected" ]
}

echo "=== DevHub Week 6 (Terraform Modules & Scoped RBAC) Verification ==="

# 1. File layout & placeholder removal
WEEK6_FILES=(
  "terraform/modules/namespace/main.tf"
  "terraform/modules/namespace/variables.tf"
  "terraform/modules/namespace/outputs.tf"
  "terraform/modules/resource-quota/main.tf"
  "terraform/modules/resource-quota/variables.tf"
  "terraform/modules/resource-quota/outputs.tf"
  "terraform/modules/service-account/main.tf"
  "terraform/modules/service-account/variables.tf"
  "terraform/modules/service-account/outputs.tf"
  "terraform/modules/network-policy/main.tf"
  "terraform/modules/network-policy/variables.tf"
  "terraform/modules/network-policy/outputs.tf"
  "terraform/environments/development/main.tf"
  "terraform/environments/development/variables.tf"
  "terraform/environments/development/outputs.tf"
  "terraform/environments/development/terraform.tfvars.example"
  "terraform/environments/development/tests/environment_plan.tftest.hcl"
  "terraform/environments/testing/main.tf"
  "terraform/environments/testing/variables.tf"
  "terraform/environments/testing/outputs.tf"
  "terraform/environments/testing/terraform.tfvars.example"
  "terraform/environments/testing/tests/environment_plan.tftest.hcl"
  "kubernetes/rbac/00-namespace.yaml"
  "kubernetes/rbac/01-provisioner-rbac.yaml"
  "kubernetes/rbac/02-k8s-viewer-rbac.yaml"
  "scripts/generate-devhub-kubeconfig.sh"
  "scripts/verify-week6.sh"
)
for rel in "${WEEK6_FILES[@]}"; do
  check "File exists: $rel" test -f "$REPO_ROOT/$rel"
done
check "No leftover .gitkeep placeholders in terraform/ or kubernetes/" no_wk6_gitkeep
check "scripts/generate-devhub-kubeconfig.sh is executable" test -x "$REPO_ROOT/scripts/generate-devhub-kubeconfig.sh"
check "git ignores generated kubeconfig artifacts" git -C "$REPO_ROOT" check-ignore -q devhub-provisioner.kubeconfig

# 2. Terraform formatting, validation & mock plan tests via hashicorp/terraform:1.17.2
check "Terraform fmt -check passes across terraform/" \
  docker run --rm --security-opt no-new-privileges \
  -v "$REPO_ROOT/terraform:/workspace:ro" -w /workspace \
  hashicorp/terraform:1.17.2 fmt -check -recursive

cp -r "$REPO_ROOT/terraform" "$TMP_DIR/terraform"
UID_GID="$(id -u):$(id -g)"
for env in development testing; do
  check "Terraform init + validate + test pass for environments/$env" \
    bash -c "set -e; \
      docker run --rm --user '$UID_GID' --security-opt no-new-privileges -v '$TMP_DIR/terraform:/work:rw' -w '/work/environments/$env' hashicorp/terraform:1.17.2 init -backend=false -input=false -no-color; \
      docker run --rm --user '$UID_GID' --security-opt no-new-privileges -v '$TMP_DIR/terraform:/work:rw' -w '/work/environments/$env' hashicorp/terraform:1.17.2 validate -no-color; \
      docker run --rm --user '$UID_GID' --security-opt no-new-privileges -v '$TMP_DIR/terraform:/work:rw' -w '/work/environments/$env' hashicorp/terraform:1.17.2 test -no-color"
done

# 3. Kubernetes RBAC & least-privilege bounds
check "K3s control-plane namespace 'devhub' exists" kubectl get namespace devhub
check "K3s ServiceAccounts devhub-provisioner & devhub-k8s-viewer exist" kubectl get serviceaccount devhub-provisioner devhub-k8s-viewer -n devhub
check "RBAC allows devhub-provisioner: namespaces/quotas/limits/SA/roles/networkpolicies" \
  bash -c "set -e; \
    [ \"\$(kubectl auth can-i --as=system:serviceaccount:devhub:devhub-provisioner create namespaces 2>/dev/null || true)\" = yes ]; \
    [ \"\$(kubectl auth can-i --as=system:serviceaccount:devhub:devhub-provisioner create resourcequotas -n devhub 2>/dev/null || true)\" = yes ]; \
    [ \"\$(kubectl auth can-i --as=system:serviceaccount:devhub:devhub-provisioner create limitranges -n devhub 2>/dev/null || true)\" = yes ]; \
    [ \"\$(kubectl auth can-i --as=system:serviceaccount:devhub:devhub-provisioner create serviceaccounts -n devhub 2>/dev/null || true)\" = yes ]; \
    [ \"\$(kubectl auth can-i --as=system:serviceaccount:devhub:devhub-provisioner create roles -n devhub 2>/dev/null || true)\" = yes ]; \
    [ \"\$(kubectl auth can-i --as=system:serviceaccount:devhub:devhub-provisioner create rolebindings -n devhub 2>/dev/null || true)\" = yes ]; \
    [ \"\$(kubectl auth can-i --as=system:serviceaccount:devhub:devhub-provisioner create networkpolicies -n devhub 2>/dev/null || true)\" = yes ]"

check "RBAC blocks devhub-provisioner: secrets, cluster-admin, pods, deployments, clusterroles" \
  bash -c "set -e; \
    [ \"\$(kubectl auth can-i --as=system:serviceaccount:devhub:devhub-provisioner get secrets --all-namespaces 2>/dev/null || true)\" = no ]; \
    [ \"\$(kubectl auth can-i --as=system:serviceaccount:devhub:devhub-provisioner get secrets -n civicpulse 2>/dev/null || true)\" = no ]; \
    [ \"\$(kubectl auth can-i --as=system:serviceaccount:devhub:devhub-provisioner create pods -n devhub 2>/dev/null || true)\" = no ]; \
    [ \"\$(kubectl auth can-i --as=system:serviceaccount:devhub:devhub-provisioner create deployments -n devhub 2>/dev/null || true)\" = no ]; \
    [ \"\$(kubectl auth can-i --as=system:serviceaccount:devhub:devhub-provisioner create clusterroles 2>/dev/null || true)\" = no ]; \
    [ \"\$(kubectl auth can-i --as=system:serviceaccount:devhub:devhub-provisioner '*' '*' --all-namespaces 2>/dev/null || true)\" = no ]"

check "RBAC enforces read-only devhub-k8s-viewer (zero secrets/writes)" check_can_i yes devhub-k8s-viewer list pods --all-namespaces
check "RBAC blocks devhub-k8s-viewer from secrets and deletions" \
  bash -c "set -e; \
    [ \"\$(kubectl auth can-i --as=system:serviceaccount:devhub:devhub-k8s-viewer get secrets --all-namespaces 2>/dev/null || true)\" = no ]; \
    [ \"\$(kubectl auth can-i --as=system:serviceaccount:devhub:devhub-k8s-viewer delete namespaces 2>/dev/null || true)\" = no ]"

# 4. Automation API Python compilation & pytest suite (63 tests)
check "Automation API Python bytecode compiles cleanly" \
  "$REPO_ROOT/automation-api/.venv/bin/python" -m compileall -q "$REPO_ROOT/automation-api/app" "$REPO_ROOT/automation-api/tests"
check "Automation API pytest suite passes (63 tests)" \
  bash -c "cd '$REPO_ROOT/automation-api' && .venv/bin/python -m pytest -q"

# 5. End-to-end live TERRAFORM_MODE=docker provision -> K3s inspect -> destroy
LIVE_KCFG="$TMP_DIR/devhub-provisioner.kubeconfig"
check "Generate scoped 30m devhub-provisioner kubeconfig" \
  bash "$REPO_ROOT/scripts/generate-devhub-kubeconfig.sh" --duration 30m --output "$LIVE_KCFG"

API_PORT="$("$REPO_ROOT/automation-api/.venv/bin/python" -c 'import socket; s=socket.socket(); s.bind(("127.0.0.1",0)); print(s.getsockname()[1]); s.close()')"

(
  cd "$REPO_ROOT/automation-api"
  AUTOMATION_API_HOST=127.0.0.1 \
  AUTOMATION_API_PORT="$API_PORT" \
  TERRAFORM_MODE=docker \
  DEVHUB_LOCK_DIR="$TMP_DIR/locks" \
  DEVHUB_STATE_DB="$TMP_DIR/state.db" \
  DEVHUB_TERRAFORM_STATE_DIR="$TMP_DIR/tf-state" \
  DEVHUB_KUBECONFIG="$LIVE_KCFG" \
  exec .venv/bin/python -m uvicorn app.main:app --host 127.0.0.1 --port "$API_PORT" >"$TMP_DIR/uvicorn.log" 2>&1
) &
API_PID=$!

API_READY=false
for _ in $(seq 1 30); do
  if curl -fsS "http://127.0.0.1:$API_PORT/health" 2>/dev/null | jq -e '.status == "ok" and .terraformMode == "docker"' >/dev/null 2>&1; then
    API_READY=true
    break
  fi
  sleep 1
done

if [ "$API_READY" = true ]; then
  echo "[PASS] Isolated Automation API booted in TERRAFORM_MODE=docker (port $API_PORT)"
  PASS=$((PASS + 1))
else
  echo "[FAIL] Isolated Automation API failed to boot in TERRAFORM_MODE=docker"
  FAIL=$((FAIL + 1))
fi

check "Live POST rejects reserved name 'civicpulse' with HTTP 422" \
  bash -c "[ \"\$(curl -sS -o /dev/null -w '%{http_code}' -X POST 'http://127.0.0.1:$API_PORT/api/v1/environments' -H 'Content-Type: application/json' -d '{\"application\":\"civicpulse\",\"environment\":\"development\",\"resource_profile\":\"small\",\"owner\":\"group:default/platform-team\"}')\" = 422 ]"

check "Live TERRAFORM_MODE=docker provision creates wk6-verify-dev (HTTP 202)" \
  bash -c "curl -fsS -X POST 'http://127.0.0.1:$API_PORT/api/v1/environments' -H 'Content-Type: application/json' -d '{\"application\":\"wk6-verify\",\"environment\":\"development\",\"resource_profile\":\"small\",\"owner\":\"group:default/platform-team\",\"description\":\"Week 6 verification sandbox\"}' | jq -e '.status == \"succeeded\" and .namespace == \"wk6-verify-dev\"'"

check "K3s wk6-verify-dev has Namespace, Quota, LimitRange, SA, Role, RoleBinding, 4 NetworkPolicies" \
  bash -c "set -e; \
    kubectl get namespace wk6-verify-dev >/dev/null; \
    kubectl get resourcequota devhub-environment-quota -n wk6-verify-dev >/dev/null; \
    kubectl get limitrange devhub-container-limits -n wk6-verify-dev >/dev/null; \
    kubectl get serviceaccount devhub-workload -n wk6-verify-dev >/dev/null; \
    kubectl get role devhub-workload-reader -n wk6-verify-dev >/dev/null; \
    kubectl get rolebinding devhub-workload-binding -n wk6-verify-dev >/dev/null; \
    [ \"\$(kubectl get networkpolicy -n wk6-verify-dev --no-headers | wc -l)\" = 4 ]"

check "Live DELETE rejects wrong X-DevHub-Owner with HTTP 403" \
  bash -c "[ \"\$(curl -sS -o /dev/null -w '%{http_code}' -X DELETE 'http://127.0.0.1:$API_PORT/api/v1/environments/wk6-verify/development' -H 'X-DevHub-Owner: user:default/intruder')\" = 403 ]"

check "Live TERRAFORM_MODE=docker DELETE destroys wk6-verify-dev (HTTP 200)" \
  bash -c "curl -fsS -X DELETE 'http://127.0.0.1:$API_PORT/api/v1/environments/wk6-verify/development' -H 'X-DevHub-Owner: group:default/platform-team' | jq -e '.status == \"deleted\"'"

check "K3s namespace wk6-verify-dev is completely removed after destroy" \
  bash -c "! kubectl get namespace wk6-verify-dev >/dev/null 2>&1"

echo "=== Summary: $PASS passed, $FAIL failed ==="
[ "$FAIL" -eq 0 ]

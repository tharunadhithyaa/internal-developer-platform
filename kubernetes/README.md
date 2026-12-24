# DevHub Kubernetes RBAC & Access Setup (`kubernetes`)

Least-privilege Kubernetes manifests and kubeconfig helpers for DevHub on the shared local K3s cluster (`draken`). DevHub **never** requests `cluster-admin` and **never** accesses the existing `civicpulse` namespace or its monitoring stack.

---

## Manifest Inventory (`kubernetes/rbac/`)

| File | Objects Created | Purpose & Boundaries |
|---|---|---|
| [`00-namespace.yaml`](rbac/00-namespace.yaml) | `Namespace/devhub` | Isolated control-plane namespace holding DevHub ServiceAccounts (reserved against tenant provisioning). |
| [`01-provisioner-rbac.yaml`](rbac/01-provisioner-rbac.yaml) | `ServiceAccount/devhub-provisioner`, `ClusterRole`, `ClusterRoleBinding` | Used by Terraform (`TERRAFORM_MODE=docker`) to manage tenant `namespaces`, `resourcequotas`, `limitranges`, `serviceaccounts`, `roles`, `rolebindings`, and `networkpolicies`, plus read-only `configmaps` (required by K8s RBAC privilege-escalation rules to create `devhub-workload-reader` without granting `escalate`). **Zero `secrets`, zero `pods`/`deployments`, zero `clusterroles`, zero `cluster-admin`.** |
| [`02-k8s-viewer-rbac.yaml`](rbac/02-k8s-viewer-rbac.yaml) | `ServiceAccount/devhub-k8s-viewer`, `ClusterRole`, `ClusterRoleBinding` | Strictly read-only (`get`, `list`, `watch`) inspection role for workload/metrics resources (`pods`, `deployments`, `services`, `ingresses`, `events`, `resourcequotas`, `limitranges`, `metrics.k8s.io/pods`) for Backstage Kubernetes integration. **Zero `secrets` and zero mutations.** |

---

## Apply RBAC & Generate Scoped Kubeconfig

```bash
cd /mnt/d/Project/DevHub/internal-developer-platform

# 1. Apply DevHub control-plane namespace and scoped ServiceAccounts
kubectl apply -f kubernetes/rbac/

# 2. Generate a short-lived gitignored kubeconfig for Terraform automation (24h default TTL)
bash scripts/generate-devhub-kubeconfig.sh
# Optional read-only viewer token:
# bash scripts/generate-devhub-kubeconfig.sh --viewer --duration 24h
```

[`scripts/generate-devhub-kubeconfig.sh`](../scripts/generate-devhub-kubeconfig.sh) embeds only the cluster CA certificate and a bound `kubectl create token` JWT (`chmod 600`) into `devhub-provisioner.kubeconfig` (gitignored via `*kubeconfig*` in `.gitignore`), never copying cluster-admin keys.

---

## Verify Least-Privilege Boundaries (`kubectl auth can-i`)

```bash
# Allowed infrastructure actions for devhub-provisioner:
kubectl auth can-i --as=system:serviceaccount:devhub:devhub-provisioner create namespaces          # yes
kubectl auth can-i --as=system:serviceaccount:devhub:devhub-provisioner create resourcequotas -n devhub  # yes
kubectl auth can-i --as=system:serviceaccount:devhub:devhub-provisioner create networkpolicies -n devhub # yes

# Blocked high-privilege / tenant-violation actions:
kubectl auth can-i --as=system:serviceaccount:devhub:devhub-provisioner get secrets --all-namespaces     # no
kubectl auth can-i --as=system:serviceaccount:devhub:devhub-provisioner get secrets -n civicpulse        # no
kubectl auth can-i --as=system:serviceaccount:devhub:devhub-provisioner create pods -n devhub            # no
kubectl auth can-i --as=system:serviceaccount:devhub:devhub-provisioner create clusterroles              # no
kubectl auth can-i --as=system:serviceaccount:devhub:devhub-provisioner '*' '*' --all-namespaces         # no
```

### WSL2 Docker Desktop Note
K3s listens on `*:6443` inside Ubuntu (`draken`) and includes `DNS:kubernetes` in its API TLS SANs. During `TERRAFORM_MODE=docker` runs, [`TerraformRunner`](../automation-api/app/services/terraform_runner.py) automatically bridges loopback kubeconfigs across an ephemeral `127.0.0.1` relay with `--add-host kubernetes:host-gateway` and passes `KUBE_CONFIG_PATH=/kubeconfig/config:ro` so ephemeral non-root containers verify K3s TLS cleanly without modifying K3s daemon flags.

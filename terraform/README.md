# DevHub Terraform Modules & Environments (`terraform`)

Declarative Kubernetes Infrastructure-as-Code (`hashicorp/terraform:1.17.2`, `hashicorp/kubernetes ~> 3.0`) that provisions and destroys isolated `development` (`<application>-dev`) and `testing` (`<application>-testing`) sandbox namespaces on K3s (`draken`).

Workload deployments stay in [`devhub-gitops-config`](https://github.com/tharunadhithyaa/devhub-gitops-config) (managed via Argo CD); this directory manages **environment infrastructure only**.

---

## Directory Layout

```text
terraform/
├── modules/
│   ├── namespace/          # kubernetes_namespace_v1 with DevHub labels, owner annotations, reserved-name blocks
│   ├── resource-quota/     # kubernetes_resource_quota_v1 + kubernetes_limit_range_v1 from fixed resource profiles
│   ├── service-account/    # Least-privilege workload ServiceAccount (no auto token) + configmaps-only Role/Binding
│   └── network-policy/     # Default-deny + intra-namespace + kube-system DNS (53) + monitoring scrape (8080)
└── environments/
    ├── development/        # Root composition for `<application>-dev` + terraform.tfvars.example + mock .tftest.hcl
    └── testing/            # Root composition for `<application>-testing` + terraform.tfvars.example + mock .tftest.hcl
```

---

## Guardrails & Module Contracts

All four modules and both environment roots mirror the **Automation API** input contract cleanly:

1. **Allowlisted Variables Only (10 inputs matching `TerraformRunner.ALLOWED_TF_VAR_KEYS`):**
   - `application`, `environment` (`development` | `testing`), `namespace` (`<application>-dev` | `<application>-testing`), `owner`, `resource_profile` (`small` | `medium` | `large`), `cpu_request`, `memory_request`, `cpu_limit`, `memory_limit`, `max_pods`.
2. **HCL Validation Guardrails (Defense-in-Depth):**
   - Blocks all 10 reserved namespaces (`default`, `kube-system`, `kube-public`, `kube-node-lease`, `argocd`, `monitoring`, `civicpulse`, `devhub`, `traefik`, `postgres`) plus any `civicpulse*` prefix.
   - Enforces DNS-1123 naming (`^[a-z][a-z0-9-]{1,61}[a-z0-9]$`) and cross-checks `namespace == "<application>-dev"` (in `environments/development`) or `"<application>-testing"` (in `environments/testing`).
3. **Owner Labels vs Annotations:**
   - Kubernetes labels reject `:` and `/`, so `modules/namespace` stores a normalized owner label (`devhub.io/owner: group-default-backend-developers`) while preserving the exact Backstage ref in `metadata.annotations["devhub.io/owner"]`.
4. **LimitRange Compatibility with Golden-Path Templates:**
   - `modules/resource-quota` sets container defaults (`min: 25m/32Mi`, `default_request: 50m/64Mi`, `default: 150m/128Mi`, `max: var.cpu_limit/var.memory_limit`), verified compatible with Week 4 Node.js & Python deployment specs (`100m`/`128Mi` request, `250m`/`256Mi` limit).
5. **Network Isolation:**
   - `modules/network-policy` applies four additive `kubernetes_network_policy_v1` resources (`devhub-default-deny`, `devhub-allow-same-namespace`, `devhub-allow-dns-egress`, `devhub-allow-monitoring-scrape`), isolating every tenant from `civicpulse` and allowing only CoreDNS (`kubernetes.io/metadata.name=kube-system`, port `53` TCP/UDP) and Prometheus scrapes (`kubernetes.io/metadata.name=monitoring`, port `8080` TCP).

---

## State Isolation & Validation Commands

When executed via `automation-api` (`TERRAFORM_MODE=docker`), `TerraformRunner` mounts `terraform/` read/write at `/workspace`, stores provider plugins under `DEVHUB_TERRAFORM_STATE_DIR` (`TF_DATA_DIR=/state/.terraform/<environment>`), and isolates per-application state files via `-state=/state/<namespace>.tfstate`.

```bash
cd /mnt/d/Project/DevHub/internal-developer-platform

# 1. Check HCL formatting across all modules and roots
docker run --rm --security-opt no-new-privileges \
  -v "$PWD/terraform:/workspace:ro" -w /workspace \
  hashicorp/terraform:1.17.2 fmt -check -recursive -diff

# 2. Run native Terraform validation & mock_provider plan tests on temp copies
cp -r terraform /tmp/tf-check
for env in development testing; do
  docker run --rm --user "$(id -u):$(id -g)" --security-opt no-new-privileges \
    -v /tmp/tf-check:/work:rw -w "/work/environments/$env" \
    hashicorp/terraform:1.17.2 init -backend=false -input=false -no-color
  docker run --rm --user "$(id -u):$(id -g)" --security-opt no-new-privileges \
    -v /tmp/tf-check:/work:rw -w "/work/environments/$env" \
    hashicorp/terraform:1.17.2 test -no-color
done
rm -rf /tmp/tf-check
```

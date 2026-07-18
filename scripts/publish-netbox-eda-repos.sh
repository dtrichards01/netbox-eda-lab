#!/usr/bin/env bash
# Publish NetBox-EDA lab materials to GitHub (two repos).
set -euo pipefail

DOC_SRC=/mnt/c/Users/darrenri/Documents
LAB_ROOT=/mnt/c/Users/darrenri/netbox-eda-lab
PUBLIC_ROOT=/mnt/c/Users/darrenri/netbox-eda-integration

rm -rf "$LAB_ROOT" "$PUBLIC_ROOT"
mkdir -p "$LAB_ROOT"/{docs,scripts,manifests,legacy}

# --- Lab repo (as-is) ---
cp "$DOC_SRC/NetBox-EDA-Technical-Documentation.md" "$LAB_ROOT/docs/"
cp "$DOC_SRC"/*.py "$LAB_ROOT/scripts/" 2>/dev/null || true
cp "$DOC_SRC"/*.sh "$LAB_ROOT/scripts/" 2>/dev/null || true
cp "$DOC_SRC"/*.yaml "$LAB_ROOT/manifests/" 2>/dev/null || true
cp "$DOC_SRC/netbox-eda-modes-report.md" "$LAB_ROOT/legacy/" 2>/dev/null || true
cp "$DOC_SRC/netbox-to-eda-import-guide.md" "$LAB_ROOT/legacy/" 2>/dev/null || true

cat > "$LAB_ROOT/README.md" <<'EOF'
# NetBox ↔ EDA Lab (internal)

Private lab workspace for Nokia EDA + NetBox integration on `kind-eda-demo-wsl2`.

## Contents

| Path | Description |
|------|-------------|
| `docs/NetBox-EDA-Technical-Documentation.md` | Canonical technical doc (v1.47+) |
| `scripts/` | NetBox Django shell scripts + orchestration shell scripts |
| `manifests/` | Kubernetes YAML (Instance, Allocation, ApplyTopology, secrets) |
| `legacy/` | Superseded informal notes |

## Quick start

1. Open `docs/NetBox-EDA-Technical-Documentation.md` (not the Cursor canvas).
2. Run kubectl from **WSL** against `kind-eda-demo-wsl2`.
3. Mode B: `bash scripts/run-mode-b-fabric-dc2.sh`
4. Allocations: `bash scripts/setup-allocations-both-namespaces.sh`
5. Verify: `bash scripts/verify-allocations-both.sh`

## Public distribution

Sanitized copy for third parties: [netbox-eda-integration](https://github.com/dtrichards01/netbox-eda-integration)
EOF

cat > "$LAB_ROOT/.gitignore" <<'EOF'
*.pyc
__pycache__/
.DS_Store
Thumbs.db
EOF

# --- Public repo (sanitized) ---
mkdir -p "$PUBLIC_ROOT"/{docs,scripts,manifests}

ESSENTIAL_SCRIPTS=(
  nb-seed-eda-catalog.py
  nb-fix-platforms.py
  nb-run-seed-catalog.sh
  nb-test-fabric-dc2.py
  nb-setup-fabric-dc2-prereqs.py
  nb-test-allocation-pools-fabric-dc2.py
  nb-test-allocation-pools-clab3tier.py
  run-mode-b-fabric-dc2.sh
  setup-allocations-both-namespaces.sh
  verify-allocations-both.sh
  verify-fabric-dc2-final.sh
)

ESSENTIAL_MANIFESTS=(
  instance-fabric-dc2.yaml
  applytopology-fabric-dc2.yaml
  allocations-fabric-dc2.yaml
  allocations-clab-3-tier-leaf-spine-dcgw.yaml
  applyallocation-refresh-fabric-dc2-asn.yaml
)

for f in "${ESSENTIAL_SCRIPTS[@]}"; do
  cp "$DOC_SRC/$f" "$PUBLIC_ROOT/scripts/"
done
for f in "${ESSENTIAL_MANIFESTS[@]}"; do
  cp "$DOC_SRC/$f" "$PUBLIC_ROOT/manifests/"
done

# Sanitize doc paths for third parties
sed \
  -e 's|C:\\\\Users\\\\darrenri\\\\Documents|./scripts|g' \
  -e 's|C:/Users/darrenri/Documents|./scripts|g' \
  -e 's|/mnt/c/Users/darrenri/Documents|./scripts|g' \
  -e 's|/mnt/c/Users/darrenri/AppData/Local/Temp|./manifests|g' \
  -e 's|C:\\\\Users\\\\darrenri\\\\AppData\\\\Local\\\\Temp|./manifests|g' \
  "$DOC_SRC/NetBox-EDA-Technical-Documentation.md" > "$PUBLIC_ROOT/docs/NetBox-EDA-Technical-Documentation.md"

# Sanitize shell scripts
for f in "$PUBLIC_ROOT/scripts"/*.sh; do
  sed -i \
    -e 's|/mnt/c/Users/darrenri/Documents|$(dirname "$0")|g' \
    -e 's|DOC=/mnt/c/Users/darrenri/Documents|DOC=$(dirname "$0")|g' \
    -e 's|DOC_DIR=/mnt/c/Users/darrenri/Documents|DOC_DIR=$(dirname "$0")|g' \
    "$f"
done

# Secret templates
cat > "$PUBLIC_ROOT/manifests/secrets-fabric-dc2.yaml.example" <<'EOF'
apiVersion: v1
kind: Secret
metadata:
  name: netbox-api-token
  namespace: fabric-dc2
type: Opaque
stringData:
  apiToken: "<YOUR_NETBOX_API_TOKEN>"
---
apiVersion: v1
kind: Secret
metadata:
  name: netbox-webhook-signature
  namespace: fabric-dc2
type: Opaque
stringData:
  signatureKey: "<UNIQUE_WEBHOOK_SECRET_PER_NAMESPACE>"
EOF

cat > "$PUBLIC_ROOT/manifests/secrets-clab-3-tier-leaf-spine-dcgw.yaml.example" <<'EOF'
apiVersion: v1
kind: Secret
metadata:
  name: netbox-api-token
  namespace: clab-3-tier-leaf-spine-dcgw
type: Opaque
stringData:
  apiToken: "<YOUR_NETBOX_API_TOKEN>"
---
apiVersion: v1
kind: Secret
metadata:
  name: netbox-webhook-signature
  namespace: clab-3-tier-leaf-spine-dcgw
type: Opaque
stringData:
  signatureKey: "<UNIQUE_WEBHOOK_SECRET_PER_NAMESPACE>"
EOF

cat > "$PUBLIC_ROOT/README.md" <<'EOF'
# NetBox ↔ EDA Integration Guide

Technical documentation and lab scripts for integrating **Nokia Event-Driven Automation (EDA)** with **NetBox**.

Covers two topology modes:

- **Mode A** — EDA owns topology; NetBox mirrors DCIM (`sync.enabled: true`)
- **Mode B** — NetBox designs the fabric; EDA imports via `ApplyTopology` (`sync.enabled: false`)

Plus **IPAM allocation pools** (VLAN, ASN, system IP, management IP, ISL subnets) decoupled from DCIM.

## Start here

1. Read [`docs/NetBox-EDA-Technical-Documentation.md`](docs/NetBox-EDA-Technical-Documentation.md) (v1.47+)
2. Copy `manifests/*.yaml.example` → remove `.example`, fill in secrets
3. Run scripts from WSL against your EDA cluster + NetBox pod

## Repository layout

| Path | Contents |
|------|----------|
| `docs/` | Full technical documentation |
| `scripts/` | NetBox Django ORM scripts + lab orchestration |
| `manifests/` | Kubernetes CR examples (Instance, Allocation, ApplyTopology) |

## Lab prerequisites

- Kubernetes cluster with Nokia EDA installed
- NetBox (tested with NetBox 4.x)
- `kubectl`, `edactl` (via EDA toolbox pod)
- Containerlab fabric optional (Mode A baseline)

## Known limitations (lab-validated)

- **Mode B ASN allocation** requires `sync.enabled: true` site cache — expect 4/5 pools matched in Mode B; use Mode A for full ASN testing
- NetBox 4.x cable type must be valid (e.g. `cat6`, not `mmr`)
- Do not tag NetBox devices with `eda.nokia.com/source=netbox` — use `site=<siteName>` instead

## License

Documentation and scripts provided as-is for lab and educational use. Nokia EDA and NetBox are trademarks of their respective owners.
EOF

cat > "$PUBLIC_ROOT/.gitignore" <<'EOF'
*.pyc
__pycache__/
.DS_Store
secrets-*.yaml
!secrets-*.yaml.example
EOF

# --- Git: lab repo (private) ---
cd "$LAB_ROOT"
git init -b main
git add -A
git commit -m "$(cat <<'EOF'
Initial commit: NetBox-EDA lab workspace (as-is).

Includes technical documentation v1.47, Mode A/B scripts, manifests,
and diagnostic helpers from kind-eda-demo-wsl2 lab validation.
EOF
)"

if gh repo view dtrichards01/netbox-eda-lab >/dev/null 2>&1; then
  git remote add origin git@github.com:dtrichards01/netbox-eda-lab.git 2>/dev/null || git remote set-url origin git@github.com:dtrichards01/netbox-eda-lab.git
  git push -u origin main
else
  gh repo create dtrichards01/netbox-eda-lab --private --source=. --remote=origin --push --description "NetBox-EDA integration lab (internal, as-is)"
fi

# --- Git: public repo ---
cd "$PUBLIC_ROOT"
git init -b main
git add -A
git commit -m "$(cat <<'EOF'
Initial release: NetBox-EDA integration guide for third parties.

Sanitized documentation (relative paths), essential lab scripts,
manifest templates with placeholder secrets, and known limitations
from Mode A/B lab validation.
EOF
)"

if gh repo view dtrichards01/netbox-eda-integration >/dev/null 2>&1; then
  git remote add origin git@github.com:dtrichards01/netbox-eda-integration.git 2>/dev/null || git remote set-url origin git@github.com:dtrichards01/netbox-eda-integration.git
  git push -u origin main
else
  gh repo create dtrichards01/netbox-eda-integration --public --source=. --remote=origin --push --description "NetBox ↔ EDA integration guide — docs, scripts, and lab manifests"
fi

echo "Done."
echo "Private lab:  https://github.com/dtrichards01/netbox-eda-lab"
echo "Public guide: https://github.com/dtrichards01/netbox-eda-integration"

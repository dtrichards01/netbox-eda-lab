# NetBox ↔ EDA Lab (internal)

Private lab workspace for Nokia EDA + NetBox integration on `kind-eda-demo-wsl2`.

## Contents

| Path | Description |
|------|-------------|
| `docs/NetBox-EDA-Technical-Documentation.md` | Technical design guide (**v2.0** — part-based structure) |
| `docs/CHANGELOG.md` | Document revision history |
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

# NetBox ↔ EDA Lab — `kind-eda-demo-wsl2`

Private lab workspace for Nokia EDA + NetBox integration (same layout as `eda-dci-lab`).

| Item | Value |
|------|-------|
| Lab root | `C:\Users\darrenri\Documents\netbox-eda-lab` |
| Kubernetes | `kind-eda-demo-wsl2` (WSL) |
| NetBox UI | http://localhost:8081 |
| EDA UI | https://localhost:9443 |
| Mode A namespace | `clab-3-tier-leaf-spine-dcgw` |
| Mode B namespace | `fabric-dc2` |

## Layout

| Path | Description |
|------|-------------|
| `docs/NetBox-EDA-Technical-Documentation.md` | Technical design guide (**v2.2.1 draft**) — synced from Word v2 |
| `docs/NetBox-EDA-Technical-Documentation-v2.docx` | **Word master** (canonical — edit here first) |
| `docs/NetBox-EDA-Technical-Documentation.docx` | Word export (copy of v2) |
| `docs/NetBox-EDA-Technical-Documentation-v1.docx` | Previous Word export (superseded by v2) |
| `docs/CHANGELOG.md` | Document revision history |
| `docs/nokia-reference.docx` | Word style template |
| `scripts/` | NetBox Django ORM scripts + lab orchestration (`run-mode-b-fabric-dc2.sh`, etc.) |
| `manifests/` | Kubernetes YAML (Instance, Allocation, ApplyTopology, secrets) |
| `legacy/` | Superseded informal notes |

## Quick start

1. Open `docs/NetBox-EDA-Technical-Documentation.md` (not the Cursor canvas).
2. Run kubectl from **WSL** against `kind-eda-demo-wsl2`.
3. Mode B: `bash scripts/run-mode-b-fabric-dc2.sh`
4. Allocations: `bash scripts/setup-allocations-both-namespaces.sh`
5. Verify: `bash scripts/verify-allocations-both.sh`

## Doc maintenance

| Task | Command |
|------|---------|
| Edit document | Open `docs/NetBox-EDA-Technical-Documentation-v2.docx` (Word master) |
| Markdown → Word (optional regen) | `bash scripts/md-to-word.sh` — overwrites v2 only when markdown was edited |
| Push doc to GitHub repos | `bash scripts/sync-doc-to-repos.sh` |
| Sanitize public repo copy | `bash scripts/publish-netbox-eda-repos.sh` |

## Public distribution

Sanitized copy for third parties: [netbox-eda-integration](https://github.com/dtrichards01/netbox-eda-integration)

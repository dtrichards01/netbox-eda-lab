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
| `docs/NetBox-EDA-Technical-Documentation-public-v1.1.docx` | **Master** — audited public summary. Never regenerate or overwrite; other docs follow it |
| `docs/NetBox-EDA-Technical-Documentation.md` | Full technical guide (**v2.3 draft**) — aligned to the public v1.1 master |
| `docs/NetBox-EDA-Technical-Documentation-v2.docx` | Full guide in Word — generated from the markdown |
| `docs/NetBox-EDA-Technical-Documentation.docx` | Word export (copy of v2) |
| `docs/NetBox-EDA-Technical-Documentation-v1.docx` | Previous Word export (superseded by v2) |
| `docs/CHANGELOG.md` | Document revision history |
| `docs/EDA-Install-Egress-Firewall-Requirements v1-shared.docx` | **EDA egress firewall Word master** — do not edit unless Darren explicitly approves |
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

## After laptop reboot (WSL `kind-eda-demo-wsl2`)

Zscaler MITM breaks AppStore catalogs, ASVR Artifact downloads, NQL, Ask EDA, and **Discord** (`eda-notifier`) until:

```bash
~/Projects/eda-mcp-client/scripts/fix_eda_proxy_ca_trust.sh
```

That re-patches core Deployments **and** re-applies `eda-zscaler-shadow-ca` + mutating webhook `eda-zscaler-trust-webhook` (Discord is a derived App — do **not** `kubectl patch deploy eda-notifier`). Sources in this repo: `scripts/fix_eda_proxy_ca_trust.sh`, `scripts/zscaler-notifier-trust/`. Details: Cursor skill **eda-mcp**.

Then recover CLAB nodes if needed (`recover-clab-sros-pe.sh`). See **eda-branch**.

## Doc maintenance

| Task | Command |
|------|---------|
| Edit master | Open `docs/NetBox-EDA-Technical-Documentation-public-v1.1.docx` in Word (author only) |
| Edit full guide | Edit the markdown, then `bash scripts/md-to-word.sh` (rewrites v2 and the export; never touches public v1.1) |
| EDA egress firewall | **Master:** `docs/EDA-Install-Egress-Firewall-Requirements v1-shared.docx` — do not edit unless Darren explicitly approves |
| Push doc to GitHub repos | `bash scripts/sync-doc-to-repos.sh` |
| Sanitize public repo copy | `bash scripts/publish-netbox-eda-repos.sh` |

## Public distribution

Sanitized copy for third parties: [netbox-eda-integration](https://github.com/dtrichards01/netbox-eda-integration)

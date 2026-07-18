# NetBox → EDA: Import Guide

End-to-end workflow for adding nodes, interfaces, and links in NetBox so they appear in EDA.

> **Lab lesson:** Keep NetBox-sourced topology in a **dedicated EDA namespace**. Do not mix with Containerlab / EDA-managed fabric in the same namespace — `ApplyTopology` reconcile will delete anything not in the NetBox site spec.

---

## Architecture principle

```
┌─────────────────────────────────────────────────────────────┐
│  Namespace A (e.g. clab-srl-leaf-spine-dcgw)                │
│  EDA-managed: Containerlab, sync.enabled=true               │
│  NetBox mirror: EDAManaged tag, site clab-...               │
│  Direction: EDA → NetBox                                    │
└─────────────────────────────────────────────────────────────┘

┌─────────────────────────────────────────────────────────────┐
│  Namespace B (e.g. fabric-dc2)  ← CREATE THIS FOR NETBOX    │
│  NetBox-managed: planned site, no EDAManaged                  │
│  Direction: NetBox → EDA (ApplyTopology)                    │
│  Do NOT mix with live clab / reconcile will delete orphans  │
└─────────────────────────────────────────────────────────────┘
```

| Concept | Where it lives | Notes |
|---------|----------------|-------|
| **K8s namespace** | EDA | You create this first. All CRs live here. |
| **NetBox site** | NetBox | Becomes a **label** on TopoNode (`site: fabric-dc2`), not a namespace. |
| **Node profile** | EDA NodeProfile + NetBox device **tag** | Tag: `eda.nokia.com/node-profile=<NodeProfile name>` |

**Namespace comes from EDA, not NetBox.** NetBox has sites/devices; EDA decides which namespace they land in (via where `Instance` + `ApplyTopology` CRs are created).

---

## Phase 1 — EDA: create and bootstrap the namespace

### Step 1.1 — Create a dedicated namespace

```bash
kubectl create namespace fabric-dc2
```

Use one namespace per NetBox-sourced fabric. **Do not** reuse the clab / EDA-managed namespace.

### Step 1.2 — Bootstrap namespace prerequisites

**Recommended:** copy baseline resources from a template namespace:

```bash
kubectl exec -n eda-system deploy/eda-toolbox -- \
  edactl namespace bootstrap create --from-namespace clab-srl-leaf-spine-dcgw fabric-dc2
```

This typically brings across:

| Resource | Purpose |
|----------|---------|
| **NodeProfile** | OS image, version, NPP port, linked **NodeUser** |
| **NodeUser** | SSH / users / groups; must **select** imported nodes via `nodeSelector` |
| **Init** (`bootstrap.eda.nokia.com/v1`) | Day-0 bootstrap (mgmt routes, etc.) for onboarded nodes |
| **Manifests / AAA / certs** | Supporting config referenced by profiles |

**Or create manually** — minimum for NetBox import:

```yaml
# NodeProfile — name must match NetBox tag value
apiVersion: core.eda.nokia.com/v1
kind: NodeProfile
metadata:
  name: fabric-dc2-srlinux-26.3.1
  namespace: fabric-dc2
spec:
  operatingSystem: srl
  version: 26.3.1
  nodeUser: admin          # must exist in same namespace
  # ... image, transport, etc.
```

```yaml
# NodeUser — must select NetBox-imported nodes via label
apiVersion: core.eda.nokia.com/v1
kind: NodeUser
metadata:
  name: admin
  namespace: fabric-dc2
spec:
  groupBindings:
    - groups: [sudo]
      nodeSelector:
        - eda.nokia.com/source=netbox    # label you put on NetBox devices
```

```yaml
# Init — needed when nodes will be ZTP/onboarded (optional for design-only)
apiVersion: bootstrap.eda.nokia.com/v1
kind: Init
metadata:
  name: init-base
  namespace: fabric-dc2
spec:
  nodeSelectors:
    - eda.nokia.com/source=netbox
  mgmt:
    staticRoutes:
      - prefix: 0.0.0.0/0
        nextHop: <your-gw>
```

### Step 1.3 — NetBox integration CRs (same namespace)

**Secrets** in `fabric-dc2`:

| Secret | Key |
|--------|-----|
| `netbox-api-token` | `apiToken` (base64) |
| `netbox-webhook-signature` | `signatureKey` (base64) |

**Instance** — connects EDA to NetBox:

```yaml
apiVersion: netbox.eda.nokia.com/v1alpha1
kind: Instance
metadata:
  name: netbox
  namespace: fabric-dc2
spec:
  url: http://netbox.netbox.svc.cluster.local:80
  apiToken: netbox-api-token
  signatureKey: netbox-webhook-signature
  sync:
    enabled: false    # pure NetBox→EDA: keep false to avoid EDAManaged churn
    region: region-2  # only relevant if sync.enabled=true (EDA→NetBox push)
    tenant: tenant-b
```

| `sync.enabled` | Behaviour |
|----------------|-----------|
| `false` | NetBox is source; no EDA TopoNodes pushed back as EDAManaged |
| `true` | EDA also mirrors topology **to** NetBox (clab pattern) — avoid in NetBox-source namespace |

**Webhook in NetBox** (one-time setup):

```
https://<EDA_ADDR>:9443/core/httpproxy/v1/netbox/webhook/fabric-dc2/netbox
```

Replace `fabric-dc2` with your namespace name and `netbox` with your Instance CR name.

### Step 1.4 — Optional: allocation pools

If using NetBox VLAN / IP / ASN pools:

1. Create pools in NetBox first.
2. Create matching **Allocation** CRs in the same namespace:

```yaml
apiVersion: netbox.eda.nokia.com/v1alpha1
kind: Allocation
metadata:
  name: nb-fabric-vlan-pool
  namespace: fabric-dc2
spec:
  instanceName: netbox
  # ... pool reference
```

Trigger import with **ApplyAllocation** when needed.

### Step 1.5 — Verify prerequisites (before NetBox work)

```bash
kubectl get nodeprofiles,nodeusers,inits,instance -n fabric-dc2
```

Checklist:

- [ ] NodeProfile exists (name = value you'll use in NetBox tag)
- [ ] NodeUser exists and `nodeSelector` matches a label you'll add in NetBox
- [ ] Init exists (if nodes will onboard later)
- [ ] Instance `status.reachable: true`
- [ ] Namespace is empty of other TopoNodes/TopoLinks (or you accept reconcile risk)

---

## Phase 2 — NetBox: model the fabric

### Step 2.1 — Create site (NOT EDAManaged)

| Field | Example |
|-------|---------|
| Name | `fabric-dc2` |
| Status | `planned` → `active` when live (NetBox metadata only) |
| Region / Tenant | Per your org; matter only if `sync.enabled=true` |

**Never** import from a site EDA already owns (has `EDAManaged` tag).

### Step 2.2 — Create each SRL device

| Field | Required |
|-------|----------|
| Name | `leaf-dc2-01` (location-based names, not "planned") |
| Site | `fabric-dc2` |
| Device type | e.g. `7220 IXR-D2L` |
| **Platform** | **`srl`** (mandatory — only SRL becomes TopoNode) |
| Role | leaf / spine |
| Status | `planned` |

**Tags** (key=value — this selects node-profile):

```
eda.nokia.com/node-profile=fabric-dc2-srlinux-26.3.1
eda.nokia.com/role=leaf
eda.nokia.com/source=netbox          # must match NodeUser nodeSelector
```

> There is no NetBox dropdown for node-profile — it is set via the `eda.nokia.com/node-profile=...` tag.

### Step 2.3 — Create interfaces

DCIM → device → Interfaces, e.g.:

```
ethernet-1/49
ethernet-1/50
```

### Step 2.4 — Create cables (become TopoLinks)

DCIM → Cables → connect interface A ↔ interface B.

Optional cable tags:

```
eda.nokia.com/role=interSwitch
```

**Note:** Non-SRL devices (SR OS PE, etc.) can be cable endpoints but **will not** become TopoNodes.

---

## Phase 3 — EDA: import NetBox → TopoNodes / Interfaces / TopoLinks

### Step 3.1 — ApplyTopology workflow

```yaml
apiVersion: netbox.eda.nokia.com/v1alpha1
kind: ApplyTopology
metadata:
  name: import-fabric-dc2
  namespace: fabric-dc2          # where CRs land
spec:
  instanceName: netbox
  siteName: fabric-dc2           # NetBox site name
  deviceTags: []                 # optional; empty = all devices in site
```

**Mapping:**

| NetBox | EDA |
|--------|-----|
| Device (platform=srl, tagged) | `TopoNode` |
| Interface | `Interface` CR |
| Cable | `TopoLink` |

**Required NetBox device tags (from Nokia docs):**

| Tag | Required | Purpose |
|-----|----------|---------|
| `eda.nokia.com/node-profile=<name>` | Yes | Maps to EDA NodeProfile in same namespace |
| `eda.nokia.com/role=<role>` | Recommended | Role label on TopoNode |
| Platform = `srl` | Yes | Only SRL devices become TopoNodes |

### Step 3.2 — Reconcile vs Create (critical)

| Operation | Use when |
|-----------|----------|
| **Reconcile** (`ApplyTopology`) | Dedicated empty namespace; full site import |
| **Create** (`NetworkTopology` `operation: create`) | Add nodes/links without deleting existing |
| **Manual `kubectl apply`** | Single device/link; additive only |

`ApplyTopology` generates `NetworkTopology` with **`operation: Reconcile`**. Desired state = **only** the NetBox site. Orphans in the namespace are **deleted**.

### Step 3.3 — Planned / not-yet-onboarded nodes

| State | Settings |
|-------|----------|
| Design only (no hardware) | `onBoarded: false`, `npp.mode: null` or `emulate` |
| Live / onboarded | `productionAddress` set, `onBoarded: true`, `npp.mode: normal` |

`normal` mode without mgmt IP causes interface `failed-transaction` errors.

**NetBox site `status: planned` → `active`** is updated manually in NetBox when the site goes live. EDA does not flip this automatically.

---

## Phase 4 — Verify

```bash
kubectl get toponodes,topolinks,interfaces -n fabric-dc2
kubectl get applytopology import-fabric-dc2 -n fabric-dc2 -o yaml
```

UI: namespace `fabric-dc2` → **Topologies → Physical / Topology → Links**

---

## Master checklist

### EDA (before NetBox)

1. [ ] Create namespace `fabric-dc2`
2. [ ] `edactl namespace bootstrap create --from-namespace <template> fabric-dc2`
3. [ ] Confirm **NodeProfile** name for NetBox tags
4. [ ] Confirm **NodeUser** `nodeSelector` matches NetBox label
5. [ ] Confirm **Init** (if nodes will onboard)
6. [ ] Create secrets + **Instance** CR (`sync.enabled: false` for pure NetBox source)
7. [ ] Configure NetBox webhook URL with namespace name
8. [ ] (Optional) **Allocation** CRs for VLAN/IP/ASN pools

### NetBox

9. [ ] Create site (no EDAManaged)
10. [ ] Create devices: platform=`srl`, tags for node-profile, role, source
11. [ ] Create interfaces on devices
12. [ ] Create cables between interfaces

### EDA (import)

13. [ ] `kubectl apply` **ApplyTopology** in `fabric-dc2`
14. [ ] Verify TopoNodes, Interfaces, TopoLinks
15. [ ] For design-only: `npp.mode: emulate` if interfaces fail

### Ongoing

16. [ ] Re-run **ApplyTopology** or use **Create** to add without wiping
17. [ ] Never reconcile-import into a namespace shared with clab/EDA-managed gear

---

## Lab lessons (hard-won)

| Mistake | Fix |
|---------|-----|
| Mixed clab + NetBox planned in one namespace | Separate namespace per source |
| `ApplyTopology` reconcile in live namespace | Deleted 18 TopoNodes + all clab links |
| `npp.mode: normal` without IP | Interface `failed-transaction` |
| NodeUser didn't select NetBox nodes | Patch `nodeSelector` to match NetBox label |
| Names like `*-planned-*` | Use real site/device names; use `status: planned` for lifecycle |
| Duplicate device name across sites | Scope NetBox lookups by site |

---

## Bulk NetBox create/delete (Django ORM)

Run inside NetBox pod via `manage.py shell`:

```bash
kubectl cp script.py netbox/<pod>:/tmp/script.py
kubectl exec -n netbox <pod> -- python manage.py shell -c "exec(open('/tmp/script.py').read())"
```

**Create:** `Device.objects.create(...)`, `Interface.objects.get_or_create(...)`, `Cable.objects.create(...)`  
**Delete order:** cables → devices (interfaces cascade)

Example scripts from lab (Windows temp):

- `nb-planned-fabric-full.py` — create devices, interfaces, cables
- `nb-delete-planned-fabric.py` — delete by site + name prefix

---

## Naming conventions (production)

| Demo (avoid) | Production |
|--------------|------------|
| Site `nb-planned-fabric` | `fabric-dc2`, `pop-london-01` |
| Device `srl-leaf-planned-01` | `leaf-dc2-01` |
| Tag `netbox-planned=true` | `eda.nokia.com/source=netbox` |
| Label `netbox-planned: true` | Standard `eda.nokia.com/*` tags only |

---

## References

- EDA NetBox app docs: Instance, ApplyTopology, ApplyAllocation, EDAManaged tag
- Namespace bootstrap: `edactl namespace bootstrap create --from-namespace <src> <dst>`
- Your cluster: `kind-eda-demo-wsl2`, NetBox at `http://localhost:8081`

---

*Edit this document freely — replace `fabric-dc2`, region/tenant, and NodeProfile names with your values.*

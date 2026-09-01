# Nokia EDA — PipelineDefinitions and lab examples

| | |
|---|---|
| **Document ID** | EDA-PIPE-TD-001 |
| **Document owner** | Darren Richards, Cloud & Enterprise |
| **Status** | Lab reference |
| **Scope** | `PipelineDefinition` CRs in `netbox-eda-lab/pipelines/`, Nokia bootstrap gNOI/ZTP pipelines, CLAB vs hardware |
| **EDA release** | 26.8.1 |
| **Last updated** | 2026-09-01 |
| **Repository** | `netbox-eda-lab` |
| **YAML** | `pipelines/` |

This is lab documentation, not Nokia product documentation. Product behaviour: [Pipelines](https://docs.eda.dev/26.8/user-guide/pipelines/).

Discord / Slack chat and notifiers are **not** pipelines. See [EDA-CHAT-TN-001](EDA-Discord-Slack-Tech-Note.md).

---

## Purpose

EDA **PipelineEngine** runs a user-defined set of pre-commit and post-commit jobs when a transaction matches a `PipelineDefinition`. This document explains the model, where Nokia’s examples live, and how the lab YAML in `pipelines/` is meant to be used.

Two families of definitions ship in this repo:

| Family | Safe on host CLAB? | What it proves |
|--------|--------------------|----------------|
| **ISL-guard demos** | Yes (enable **one** at a time) | PipelineEngine on a service/fabric/drain change: pre-commit `IslPing` must pass or the commit is blocked |
| **Validation suite** | Yes (enable **one** at a time) | GitOps-style operator use cases: tenant EVPN, BGP peer, compliance, policy lint, fabric expansion, QoS, closed-loop, L3VPN. YAML under `pipelines/validation-suite/`. Label `eda.nokia.com/validation-work=true` |
| **gNOI MH tranche** | **No** for `LoadImage` / reboot | OS upgrade + per-member ESI/MH edge drain. Rehearse MH failover with a script; full path needs hardware |

All **custom** definitions are applied with **`spec.enabled: false`**. They do not run until you enable them.

**Audience:** engineers demonstrating PipelineEngine, rehearsing multihomed edge failover, or planning a hardware gNOI upgrade.

**When to use which CR, and when a Talos branch / 2nd-eye MR is the right path:** [§10](#10-when-to-use-and-when-to-use-a-branch).

---

## Table of contents

1. [Key concepts](#1-key-concepts)
2. [Where definitions live](#2-where-definitions-live)
3. [UI and CLI](#3-ui-and-cli)
4. [Inventory](#4-inventory)
5. [ISL-guard demo pipelines](#5-isl-guard-demo-pipelines)
6. [Validation suite (GitOps use cases)](#6-validation-suite-gitops-use-cases)
7. [gNOI MH tranche pipeline](#7-gnoi-mh-tranche-pipeline)
8. [CLAB vs hardware](#8-clab-vs-hardware)
9. [Apply, enable, and rollback](#9-apply-enable-and-rollback)
10. [When to use, and when to use a branch](#10-when-to-use-and-when-to-use-a-branch)
11. [Official references](#11-official-references)

---

## 1. Key concepts

Nokia terms ([Pipelines](https://docs.eda.dev/26.8/user-guide/pipelines/)):

| Term | What it is |
|------|------------|
| `PipelineDefinition` | CR that declares triggers, transaction inputs, and jobs. ShortName `pl`. Lives in **`eda-system`**. |
| `TransactionPipelineRunner` | One runner **per transaction**; coordinates every definition that matched that commit. **Main nav → Pipelines** lists these, not the YAML. |
| `PipelineRun` | One execution of one definition. Lab note: a Tekton `PipelineRun` CRD may show `Established=False` (shortName clash). Unrelated noise; ignore. |
| Job | Workflow (e.g. `IslPing`), toolbox pod steps (`runsIn: eda-toolbox`), or a nested pipeline |

`spec.enabled` defaults to **false**. Disabled definitions are not validated and are not eligible to run.

### 1.1 Matching a commit

A definition runs when **all** of the following hold:

1. `spec.enabled: true`
2. The transaction is a real commit (not dry-run). **`DeployImagePipeline.spec.dryRun` does not run pipelines.**
3. A `triggers.events.resourceTrigger` matches the GVK, change type (Create / Update / Delete), and optional field/label filters
4. Required `transaction.inputs` can be extracted from the changed objects

The commit basket can **skip** PipelineEngine (“Commit without pipeline”; `edactl … --skip-pipeline`).

### 1.2 Job graph (lab pattern)

ISL-guard demos all use the same shape:

```text
pre-check-isl-ping  →  announce  →  (commit)  →  post-check-isl-ping
```

- **Pre-commit** `IslPing` (`fabrics.eda.nokia.com/v1`) DualStack, 10 packets, 10s timeout. Failure **blocks** the commit.
- **Announce** is a toolbox `echo` so the runner log names the CR(s).
- **Post-commit** `IslPing` has `compareWith: pre-check-isl-ping` and `allowFailure: true` so a post-commit miss is visible but does not roll back by itself.

The gNOI definition is a longer graph (pre-checks → Drain → MH member down → NPP maintenance → `LoadImage` → reboot → post-checks → restore). See §7.

### 1.3 Nokia OS upgrade vs this repo

Nokia 26.8 prefers **`DeployImagePipeline`** (`os.eda.nokia.com/v1`) over the older `DeployImage` workflow. Updating `TopoNode` `spec.version` / `spec.nodeProfile` is what fires a gNOI `PipelineDefinition` whose trigger is those fields.

Nokia’s bootstrap example is named **`deployimage-gnoi-pipeline`**. This repo’s CR is **`deployimage-gnoi-mh-tranche-v1`** — a different object. Do not enable both against the same fabric.

---

## 2. Where definitions live

| Source | How it appears | Notes |
|--------|----------------|-------|
| **This repo** `pipelines/*.yaml` | You `edactl apply` into `eda-system` | Custom demos + MH tranche. Label `eda.nokia.com/demo: "true"` on demos |
| **OS app bootstrap** | OS app (`os.eda.nokia.com`) creates them at install | Label `eda.nokia.com/bootstrap: "true"`. **Not** files under playground `catalog/apps/` |
| Nokia docs example | Enable `spec.enabled` on the stock `deployimage-pipeline` | Product example, not this repo |

Inspect:

```bash
kubectl --context kind-eda-demo-wsl2 -n eda-system \
  get pipelinedefinitions.core.eda.nokia.com
```

Lab observation (26.8.1): **#2 Talos** had bootstrap `deployimage-gnoi-pipeline` and `deployimage-ztp-pipeline` after the OS app install. **#3 WSL** did not — only custom CRs from this repo.

---

## 3. UI and CLI

| Surface | What you see |
|---------|----------------|
| **Main nav → Pipelines** | `TransactionPipelineRunner` **runs**. Columns: state, duration, pipeline-run link, **transaction ID**. Empty until an **enabled** definition actually fires. Double-click a runner for pre-commit / post-commit phases. |
| **Resource browser** | Kind `PipelineDefinition` / `pl` in namespace `eda-system` (enabled flag). There is no “edit pipeline as a wizard”. |
| **Commit basket** | “Commit without pipeline” / revert without pipeline |
| **CLI** | `edactl pipeline` lists runners; `edactl apply -f …` for definitions |

---

## 4. Inventory

Files under `pipelines/`:

| File | Kind | Name | Purpose |
|------|------|------|---------|
| `demo-vnet-isl-guard-v1.yaml` | `PipelineDefinition` | `demo-vnet-isl-guard-v1` | Gate VirtualNetwork VLAN/BD/IRB/router changes on ISL ping |
| `demo-fabric-isl-guard-v1.yaml` | `PipelineDefinition` | `demo-fabric-isl-guard-v1` | Gate Fabric overlay/underlay/leaf/ISL changes on ISL ping |
| `demo-bdi-isl-guard-v1.yaml` | `PipelineDefinition` | `demo-bdi-isl-guard-v1` | Gate BridgeDomainInterconnect (DCI RT / nodes) on ISL ping |
| `demo-edge-if-guard-v1.yaml` | `PipelineDefinition` | `demo-edge-if-guard-v1` | Gate edge Interface enable/members on ISL ping |
| `demo-drain-isl-guard-v1.yaml` | `PipelineDefinition` | `demo-drain-isl-guard-v1` | Gate Drain create/update/delete on ISL ping (traffic shift, not OS upgrade) |
| `leaf-maint-drain-isolate-v1.yaml` | `PipelineDefinition` | `leaf-maint-drain-isolate-v1` | Leaf NPP maintenance + Drain + dual-homed isolate (validation-work) |
| `validation-suite/*.yaml` | `PipelineDefinition` | `val-*-v1` | GitOps validation suite (tenant, BGP, compliance, policy, fabric, QoS, closed-loop, L3VPN) |
| `deployimage-gnoi-mh-tranche-v1.yaml` | `PipelineDefinition` | `deployimage-gnoi-mh-tranche-v1` | gNOI OS upgrade + per-member MH edge drain |
| `deployimage-pipeline-mh-tranches.example.yaml` | `DeployImagePipeline` | `fabric-os-upgrade-mh-tranches` | **Example driver only** — fill `nodeProfile`, apply on **hardware** |
| `rehearse-mh-edge.sh` | script | — | CLAB MH member down/up without gNOI |
| Discord `*.yaml` | notifiers / Discord app | — | See [EDA-CHAT-TN-001](EDA-Discord-Slack-Tech-Note.md) |

Nokia-created (not in git):

| Name | Source | Purpose |
|------|--------|---------|
| `deployimage-gnoi-pipeline` | OS app bootstrap | Stock gNOI image pipeline |
| `deployimage-ztp-pipeline` | OS app bootstrap | Stock ZTP image pipeline |

---

## 5. ISL-guard demo pipelines

Use these to show PipelineEngine **without** touching OS images. Enable **one** at a time.

Shared jobs: DualStack `IslPing` pre-commit (must pass) and post-commit (`allowFailure: true`, `compareWith` the pre-check).

### 5.1 What to change in the UI

| Definition | Trigger GVK | Change types | Fields (examples) | Suggested lab action |
|------------|-------------|--------------|-------------------|----------------------|
| `demo-vnet-isl-guard-v1` | `services…/v2` `VirtualNetwork` | Create, Update | `spec.vlans`, `bridgeDomains`, `irbInterfaces`, `routers`, `bridgeInterfaces` | Add or edit a VLAN/BD/IRB on e.g. `vnet-1` |
| `demo-fabric-isl-guard-v1` | `fabrics…/v1` `Fabric` | Update | `spec.leafs`, `spines`, `superSpines`, `overlayProtocol`, `underlayProtocol`, `interSwitchLinks` | Change overlay BGP `clusterID` on e.g. `pod-1` |
| `demo-bdi-isl-guard-v1` | `services…/v2` `BridgeDomainInterconnect` | Create, Update | `spec.interconnectBGPInstance`, `nodeSelectors`, `bridgeDomainRef` | Change a DCI stitch RT or node selector |
| `demo-edge-if-guard-v1` | `interfaces…/v1` `Interface` | Update | `spec.enabled`, `spec.members` **and** label `eda.nokia.com/role=edge` | Flip a **dual-homed** LAG member so the host stays up |
| `demo-drain-isl-guard-v1` | `routing…/v1` `Drain` | Create, Update, Delete | (whole CR) | Create or toggle a Drain (AS-path prepend; no reboot) |

### 5.2 Demo procedure

1. Apply the YAML if it is not already in `eda-system` (`edactl apply -f pipelines/demo-vnet-isl-guard-v1.yaml`).
2. Patch **only that** definition: `spec.enabled: true`. Leave the others false.
3. Make **one** matching change in the fabric namespace (WSL: `clab-3-tier-leaf-spine-dcgw`).
4. Watch **Pipelines** in the UI for a runner tied to the transaction.
5. Set `spec.enabled: false` again when the demo is over.

If ISLs are down, pre-commit `IslPing` fails and the service/fabric change is **not** committed — that is the point of the demo.

---

## 6. Validation suite (GitOps use cases)

Folder: `pipelines/validation-suite/`. Index and GitOps mapping: `pipelines/validation-suite/README.md`.

Labels: `eda.nokia.com/validation-work=true`, `eda.nokia.com/validation-suite=v1`. Enable **one** at a time (several share `Router` / `Fabric` / `Policy` triggers).

EDA PipelineEngine is **not** GitLab CI. Git MR, dry-run, nightly cron, and “util > 90%” are mapped in that README to merge-request approvals, pre-commit jobs, external schedulers, and a labelled `Configlet` from `eda-alarm-watch` / OSS.

| Name | Trigger | Lint / checks |
|------|---------|----------------|
| `val-evpn-vxlan-tenant-v1` | VirtualNetwork + Router | VLAN/RT/IRB; CheckInterfaces, BGP, IslPing, SystemPing |
| `val-bgp-peer-onboard-v1` | DefaultBGPPeer | peerIP/ASN; Policy CRs must exist; BGP + IslPing |
| `val-network-compliance-v1` | NTPClient, SNMPServer, Banner, Configlet `compliance=true` | Golden servers/communities; interface check; deviation report. No Syslog CRD |
| `val-routing-policy-v1` | Policy | Fail on defaultAction Accept and bogon/default prefix accept |
| `val-fabric-expansion-v1` | Fabric leafs/spines/ISLs | Do not enable with `demo-fabric-isl-guard-v1`. Underlay here is eBGP |
| `val-qos-rollout-v1` | Ingress/Egress Policy, Queue, PolicyAttachment | Queue ID / attachment present; IslPing (no EF probe on CLAB) |
| `val-closed-loop-assurance-v1` | Configlet/Drain `closed-loop=true` | Assess + health; `AUTO_REMEDIATE` default false |
| `val-mpls-l3vpn-v1` | Router RT/EVI + RouterInterconnect | Same as lab EVPN/IPVPN RIC, not classic CLI VRF |

Related: `leaf-maint-drain-isolate-v1` (same labels).

---

## 7. gNOI MH tranche pipeline

### 7.1 What Nokia already does

Stock gNOI flow (simplified): pre-checks → BGP `Drain` → NPP `maintenance` → `LoadImage` → `Reboot` → post-checks → restore drain/NPP.

Trigger: `TopoNode` **Update** of `spec.version` and/or `spec.nodeProfile` (normally written by `DeployImagePipeline`).

### 7.2 What `deployimage-gnoi-mh-tranche-v1` adds

1. Finds **edge** `Interface` CRs that are multihomed (ESI `spec.lag.multihoming` or members on ≥2 nodes) and that touch the current batch of nodes.
2. Admin-downs **only this switch’s members** (`spec.members[].enabled: false`). Never `spec.enabled: false` on the whole Interface CR (that would drop the partner).
3. **Fails closed** if both sides of a pair are in the same batch, if no partner member stays enabled, or if a **single-homed** edge port is on the batch (`ALLOW_SINGLE_HOMED=true` to override).
4. Restores members after NPP is back to `normal` (`always()`, so a failed `LoadImage` still tries to put the edge back).

Tranche pairing is **labels**, not names. Dual-homed hosts on leaves (1+2), (3+4), (5+6) → `upgrade-tranche=odd` on 1,3,5 and `even` on 2,4,6. Odd and even must never share a `DeployImagePipeline` tranche.

### 7.3 Job order (custom definition)

| Phase | Jobs |
|-------|------|
| Pre-commit checks | `CheckInterfaces`, `CheckDefaultBgpPeers`, `IslPing`, `SystemPing` |
| Traffic shift | `apply-drain` → `disable-mh-edge` → `put-maintenance` |
| Image | `extract-nodeprofile` → `load-image` (`LoadImage`) → `reboot-and-wait` |
| Recover | `wait-for-convergence` → post-check interfaces / ISL / BGP / system ping → `remove-maintenance` → `restore-mh-edge` → `remove-drain` |

Transaction inputs: `nodes` (`TopoNode` names) and `nodeprofiles`.

### 7.4 Example driver (hardware only)

`deployimage-pipeline-mh-tranches.example.yaml`:

- Kind `DeployImagePipeline`, namespace = fabric (example: `clab-3-site-bl-spine`)
- `spec.nodeProfile` must be a real destination NodeProfile (image + YANG)
- Tranches: `upgrade-tranche=odd` then `upgrade-tranche=even`

Do **not** apply this against host CLAB TopoNodes.

---

## 8. CLAB vs hardware

An SR Linux **docker** node *is* the container image. Nokia: a gNOI software upgrade cannot run on an SR Linux docker image in Containerlab; physical hardware is required ([gNOI SW upgrade](https://learn.srlinux.dev/mgmt/gnoi_sw_upgrade/)).

To change CLAB SRL “version”, change the kind image in the topology and **redeploy**, then re-integrate / match NodeProfile. That is not this pipeline.

| Path | gNOI `LoadImage` | MH edge failover | Notes |
|------|------------------|------------------|--------|
| **Host CLAB** (3-site, 3-tier, DCI) | No | **Yes — `rehearse-mh-edge.sh`** | Do not create `DeployImagePipeline` against these TopoNodes. Pipeline reboot also hurts CLAB (gNMI netns proxy dies; dataplane veths can go missing). |
| **Real hardware** | Yes | Yes | Enable the definition, label tranches, fill `nodeProfile`, apply `DeployImagePipeline`. |
| **CX / Digital Twin** | Not gNOI | Weak | CX can respawn a sim at a new NodeProfile. That does not prove gNOI install, LACP failover on a real NIC, or reboot timers. |

### 8.1 CLAB rehearsal (recommended)

Best fabric: **3-site** on k0r4 / EDA **#2**, namespace `clab-3-site-bl-spine`. ESI LAGs in `eda-3-site-bl-spine/clab/edge-mh-lags.yaml`:

| Host LAG | Odd member | Even member |
|----------|------------|-------------|
| `lag-client-1-site-1` | `leaf-1-site-1` e1-5 | `leaf-2-site-1` e1-6 |
| `lag-client-3-site-2` | `leaf-3-site-2` e1-5 | `leaf-4-site-2` e1-6 |
| `lag-client-5-site-3` | `leaf-5-site-3` e1-5 | `leaf-6-site-3` e1-6 |

Single-homed clients sit on **even** leaves (`e1-5`). Rehearse **odd** leaves first so `ALLOW_SINGLE_HOMED=false` stays honest.

Copy `rehearse-mh-edge.sh` into eda-toolbox (LF line endings):

```bash
# Schema only — does not arm the OS-upgrade trigger
edactl apply -f deployimage-gnoi-mh-tranche-v1.yaml

# Discover what would be shut (no change)
NS=clab-3-site-bl-spine NODES='leaf-1-site-1' bash rehearse-mh-edge.sh discover

# Fail closed: both sides of a pair in one batch
NS=clab-3-site-bl-spine NODES='leaf-1-site-1 leaf-2-site-1' bash rehearse-mh-edge.sh discover
# expect ERROR: MH LAG has every member node in this tranche

# Disable this leaf’s MH member, ping the dual-homed host via leaf-2, restore
NS=clab-3-site-bl-spine NODES='leaf-1-site-1' bash rehearse-mh-edge.sh cycle
```

Expect: LACP/ESI keeps the LAG up on the partner; host ping survives the cycle. Then `edactl get interface lag-client-1-site-1 -o yaml` shows both members `enabled: true` again.

Even-leaf rehearsal hits single-homed `e1-5` and fails unless `ALLOW_SINGLE_HOMED=true` (those hosts **do** drop).

### 8.2 Hardware path

1. Label TopoNodes, for example:

   ```bash
   edactl -n <fabric-ns> label toponodes.core.eda.nokia.com leaf-1 upgrade-tranche=odd
   edactl -n <fabric-ns> label toponodes.core.eda.nokia.com leaf-2 upgrade-tranche=even
   ```

2. Confirm the destination `NodeProfile` exists.
3. Set `spec.enabled: true` on `deployimage-gnoi-mh-tranche-v1` only (leave Nokia bootstrap gNOI definition disabled).
4. Copy `deployimage-pipeline-mh-tranches.example.yaml`, set `metadata.namespace` and `spec.nodeProfile`, apply it.
5. Watch the Pipeline runner / transaction for that definition.

---

## 9. Apply, enable, and rollback

PipelineDefinition is namespaced to **`eda-system`**. From a host that has `edactl` (toolbox on #1 / #2 / #3):

```bash
edactl apply -f pipelines/demo-vnet-isl-guard-v1.yaml
edactl apply -f pipelines/leaf-maint-drain-isolate-v1.yaml
edactl apply -f pipelines/validation-suite/
edactl apply -f pipelines/deployimage-gnoi-mh-tranche-v1.yaml
edactl -n eda-system get pipelinedefinitions.core.eda.nokia.com
```

Enable a demo (example):

```bash
edactl -n eda-system patch pipelinedefinitions.core.eda.nokia.com demo-vnet-isl-guard-v1 \
  --type merge -p '{"spec":{"enabled":true}}'
```

If a rehearsal or failed gNOI-style run leaves Drain / NPP / members wrong:

```bash
edactl -n <fabric-ns> get drain
edactl -n <fabric-ns> delete drain <name>
edactl -n <fabric-ns> patch toponodes.core.eda.nokia.com <node> \
  -p '[{"op":"replace","path":"/spec/npp/mode","value":"normal"}]'
# re-apply the Interface CR (e.g. edge-mh-lags.yaml) if members were left disabled
```

---

## 10. When to use, and when to use a branch

Enable **one** `PipelineDefinition` at a time. Several share `VirtualNetwork` / `Router` / `Fabric` / `Drain` / `Interface` triggers.

Talos **main** is `https://100.124.186.55/` (host CLAB `clab-srl-leaf-spine-dcgw`). **Branch** `branch-1` is `https://100.124.186.55:9501/` (CX twin, host ns `v-branch-1`). Definitions live in **each** cluster’s `eda-system`. Applying YAML with host `kubectl` does **not** install them in the branch; rebase/restore from main or apply into the vcluster. Toggling `spec.enabled` in the branch is itself a CR diff — drop `eda-system` PipelineDefinition edits from **Merge to Main** unless you intend to arm that pipeline on live.

**Dry-run does not run pipelines.** The branch test is a real **Commit** on `:9501` (not Dry Run, not Commit without pipeline). Four-eyes is **main** EngineConfig `spec.mergeRequests.requireApproverCount: 1` and `approverCondition: WritePermissionNotRequestor`, then User A proposes / User B approves and merges.

Nokia product pages (not these CRs): [Pipelines](https://docs.eda.dev/26.8/user-guide/pipelines/), [Branches](https://docs.eda.dev/26.8/user-guide/branches/), [Merge requests](https://docs.eda.dev/26.8/user-guide/merge-requests/).

### 10.1 Decision matrix

| Use case | Pipeline | When to use it | Branch-first / 2nd-eye? |
|----------|----------|----------------|-------------------------|
| **Add or change a tenant service** (VLAN, IRB, VRF/RT) | `val-evpn-vxlan-tenant-v1` | Production-shaped GitOps: lint VLAN/RT then CheckInterfaces, BGP, IslPing, SystemPing pre-commit; same health post-commit | **Yes — preferred four-eyes demo.** Commit on `:9501` (CX), Merge to Main, second admin merges on `:443` (host CLAB). |
| Same, shortest IslPing-only gate | `demo-vnet-isl-guard-v1` | Show PipelineEngine on a VNET `spec.vlans` change without the full lint suite | Yes. Do not enable together with `val-evpn-vxlan-tenant-v1`. |
| L3VPN / DCI stitch (RIC) | `val-mpls-l3vpn-v1` | Router RT/EVI or `RouterInterconnect` — lab EVPN/IPVPN, not classic CLI VRF | Yes if the change is small and reversible. |
| Onboard a BGP peer | `val-bgp-peer-onboard-v1` | New `DefaultBGPPeer` (peerIP/ASN/policies must exist) | Yes for a **lab** peer. Do not aim this at live DCI WAN peers. |
| Routing policy lint | `val-routing-policy-v1` | `Policy` statements; fails `defaultAction: Accept` and bogon/default accept | Yes. Copy the CR first — many lab Policies will fail lint. |
| QoS intent | `val-qos-rollout-v1` | Queue / Ingress / Egress / PolicyAttachment | Yes. No EF probe on CLAB. |
| Ops compliance (NTP/SNMP/banner) | `val-network-compliance-v1` | Golden servers; Configlet labelled `compliance=true`. No Syslog CRD | Yes. |
| Fabric expansion | `val-fabric-expansion-v1` or `demo-fabric-isl-guard-v1` | Leaf/spine/ISL or overlay/underlay fields. Underlay here is **eBGP** | **Careful.** Branch is useful; merging a `spec.leafs` selector to main can drop nodes. Enable only one of these two. |
| DCI BD stitch | `demo-bdi-isl-guard-v1` | `BridgeDomainInterconnect` RT / nodes | Yes if reversible. |
| Edge LAG member change | `demo-edge-if-guard-v1` | Dual-homed `Interface` `enabled`/members, label `role=edge` | Twin rehearsal only unless you mean to change live edge. Do not enable with drain-then-edge. |
| Drain (prepend only) | `demo-drain-isl-guard-v1` | Gate Drain create/update/delete on IslPing | Twin-only. **Do not merge a Drain to main.** |
| Drain then MH isolate / restore | `val-drain-then-edge-v1` | Maintenance: you name the node via `Drain.spec.defaultRouters` → DefaultRouter `spec.node`. Drain first, then shut this node’s MH members; undrain first, then restore edge. No NPP. | **Twin-only rehearsal.** Undrain before Merge to Main. No MH LAGs on current Talos SRL DCI / WSL 3-tier — isolate warns and skips. |
| Leaf NPP maintenance | `leaf-maint-drain-isolate-v1` | You patch `TopoNode spec.npp.mode` (`role=leaf`). Creates Drain, isolates, then commits NPP `maintenance`. Hardcoded NS `clab-3-tier-leaf-spine-dcgw` | Not an MR payload. Do not enable with drain-then-edge. NPP `maintenance` is for OS/load, not a simple traffic shift. |
| OS upgrade + MH tranches | `deployimage-gnoi-mh-tranche-v1` | Hardware `DeployImagePipeline`; labels `upgrade-tranche=odd`/`even` | **No** for this MR demo. Host CLAB cannot gNOI `LoadImage`. CX ≠ gNOI. See §7–§8. |
| Closed-loop / alarm handoff | `val-closed-loop-assurance-v1` | Labelled `Configlet`/`Drain` `closed-loop=true`. No “util > 90%” trigger | OSS/alarm-watch fires the CR. Branch optional. `AUTO_REMEDIATE` default false. |

### 10.2 Recommended four-eyes demo (Talos)

1. Confirm branch UI (`:9501`) and that `val-evpn-vxlan-tenant-v1` exists in **both** PipelineDefinition lists; enable **that one only**.
2. User A on `:9501`: add an unused VLAN (and IRB if L3) on an existing VirtualNetwork in `clab-srl-leaf-spine-dcgw`. **Commit**.
3. Watch **Pipelines** in the branch (intent-lint → interfaces/BGP/ISL/system ping → commit to CX → post-checks).
4. User A: **Merge to Main**. Check **Diffs** — service CRs only, not `eda-system` pipeline enable.
5. User B on `:443`: **Approve** then **Merge**. Same pipeline runs on host CLAB.

Keep `val-drain-then-edge-v1` as a **separate** CX maintenance beat if needed; do not include the Drain in the MR.

### 10.3 Exclusive-enable (overlapping writers)

Do **not** enable together:

- `val-drain-then-edge-v1` + `demo-drain-isl-guard-v1` + `demo-edge-if-guard-v1` + `leaf-maint-drain-isolate-v1`
- `val-evpn-vxlan-tenant-v1` + `demo-vnet-isl-guard-v1`
- `val-fabric-expansion-v1` + `demo-fabric-isl-guard-v1`
- `deployimage-gnoi-mh-tranche-v1` + Nokia bootstrap `deployimage-gnoi-pipeline`

Lab notes (26.8.1): a job `if:` that reads `needs.scope` must list `scope` in `needs`; `EDAPL_OUTPUT` rejects JSON `[]`; Drain **Delete** still has `spec.enabled: true` (use a Delete-only input for leave). Host playground `edactl` has no `pipeline` subcommand; toolbox does.

---

## 11. Official references

| Topic | URL |
|-------|-----|
| EDA Pipelines (26.8) | https://docs.eda.dev/26.8/user-guide/pipelines/ |
| EDA Branches (26.8) | https://docs.eda.dev/26.8/user-guide/branches/ |
| EDA Merge requests (26.8) | https://docs.eda.dev/26.8/user-guide/merge-requests/ |
| gNOI SW upgrade / CLAB | https://learn.srlinux.dev/mgmt/gnoi_sw_upgrade/ |
| Discord / Slack lab note | [EDA-CHAT-TN-001](EDA-Discord-Slack-Tech-Note.md) |

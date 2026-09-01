# EDA pipeline validation suite

Lab `PipelineDefinition` CRs for **general pipeline validation work** (GitOps / CI/CD-style operator use cases on Nokia EDA 26.8.1).

These are **not** GitLab/GitHub workflows. EDA PipelineEngine runs when a **transaction** matches a resource trigger. Git merge request, schema CI, and production approval sit **around** EDA (git, EDA merge-request approvals, a second namespace). The YAML here is the EDA slice: intent lint, pre-commit health, commit, post-change validation.

When to pick each CR, and when a Talos branch / 2nd-eye MR is the right path: **[EDA-PIPE-TD-001 §10](../../docs/EDA-PipelineDefinitions-Technical-Documentation.md#10-when-to-use-and-when-to-use-a-branch)**.

| GitOps stage | What EDA actually does |
|--------------|------------------------|
| Git merge request | Outside EDA. 26.8 **merge requests** can require approvals before a commit lands. |
| Schema / YAML validation | Toolbox `jq` lint on the CR in the transaction (CRD already schema-validates on apply). |
| Intent validation | `CheckInterfaces`, `CheckDefaultBgpPeers`, `IslPing`, `SystemPing`, plus CR-specific lint. |
| EDA dry-run | Pipelines **do not run** on dry-run. Pre-commit jobs **are** the gate on a real commit. |
| Lab deployment | The matching commit in the fabric namespace (WSL: `clab-3-tier-leaf-spine-dcgw`). |
| Connectivity / state tests | Post-commit workflows (`allowFailure: true` unless noted). |
| Approval gate | Commit basket / EDA MR approvals — not a pipeline job. |
| Production deployment | Same definition, different cluster/NS. Not automated here. |
| Nightly compliance | EDA has **no cron trigger**. Re-apply golden CRs or `edactl apply` from an external scheduler. |
| Telemetry closed-loop | EDA has **no “util > 90%” trigger**. Pair `eda-alarm-watch` / an OSS webhook with a labelled `Configlet` (or a `Drain`) that this pipeline watches. |

All definitions:

- live in **`eda-system`**
- **`spec.enabled: false`** until you turn **one** on
- labels: `eda.nokia.com/validation-work=true`, `eda.nokia.com/validation-suite=v1`, `eda.nokia.com/demo=true`

Related (same validation-work label, not in this folder): `pipelines/leaf-maint-drain-isolate-v1.yaml`.

```bash
edactl apply -f pipelines/validation-suite/
edactl -n eda-system get pipelinedefinitions.core.eda.nokia.com -l eda.nokia.com/validation-suite=v1
```

Enable **one** at a time. Do not enable `val-drain-then-edge-v1` together with `demo-drain-isl-guard-v1`, `demo-edge-if-guard-v1`, or `leaf-maint-drain-isolate-v1`.

If a job `if:` uses `needs.scope`, that job’s `needs` must include `scope` or EDA rejects the definition (`invalid if references`) and the transaction commits with no pipeline.

`EDAPL_OUTPUT` values must be scalars (`hasMh=true`, base64 JSON). A raw `[]` fails the step (`invalid format '[]'`) and rolls back the Drain.

Delete still carries `spec.enabled: true` on the dying object. `val-drain-then-edge-v1` uses a Delete-only `deletedDrains` input so undrain is **leave**, not a second enter.

This fabric underlay is **eBGP**, not IS-IS. “IS-IS adjacencies” in generic SP decks map to **BGP + IslPing + SystemPing** here.

## Definitions

| File | Name | Trigger (EDA GVK) | What it proves |
|------|------|-------------------|----------------|
| `val-evpn-vxlan-tenant-v1.yaml` | `val-evpn-vxlan-tenant-v1` | `VirtualNetwork` + `Router` (VLAN/IRB/RT/EVI) | Tenant EVPN-VXLAN deploy lint + fabric health |
| `val-bgp-peer-onboard-v1.yaml` | `val-bgp-peer-onboard-v1` | `DefaultBGPPeer` peerIP/ASN/policies | Peer onboard; policy refs must exist |
| `val-network-compliance-v1.yaml` | `val-network-compliance-v1` | `NTPClient`, `SNMPServer`, `Banner`, labelled `Configlet` | Golden ops intent (no Syslog CRD — Configlet) |
| `val-routing-policy-v1.yaml` | `val-routing-policy-v1` | `Policy` statements/defaultAction | Default/bogon leak lint |
| `val-fabric-expansion-v1.yaml` | `val-fabric-expansion-v1` | `Fabric` leafs/spines/ISLs | New leaf join health (ZTP is Nokia’s pipeline) |
| `val-qos-rollout-v1.yaml` | `val-qos-rollout-v1` | `IngressPolicy` / `EgressPolicy` / `Queue` / `PolicyAttachment` | QoS intent lint + IslPing |
| `val-closed-loop-assurance-v1.yaml` | `val-closed-loop-assurance-v1` | `Configlet`/`Drain` label `closed-loop=true` | Event-driven handoff; no util% trigger |
| `val-mpls-l3vpn-v1.yaml` | `val-mpls-l3vpn-v1` | `Router` RT/EVI + `RouterInterconnect` | L3VPN/EVPN RIC activation |
| `val-drain-then-edge-v1.yaml` | `val-drain-then-edge-v1` | `Drain` create/enable → isolate MH edge after commit; delete/disable → restore after undrain | Combined drain + edge (do not chain demo-drain + demo-edge) |

Also labelled in this suite: `../leaf-maint-drain-isolate-v1.yaml` (NPP maintenance + its own Drain/isolate; **do not enable with** `val-drain-then-edge-v1`).

## Lab actions (WSL NS `clab-3-tier-leaf-spine-dcgw`)

Enable **one** definition, then make **one** matching change:

| Use case | Example change |
|----------|----------------|
| Tenant | Add a VLAN/IRB on an existing `VirtualNetwork`, or edit a `Router` RT |
| BGP peer | Edit `dcgw-1-dcgw-3-bgp-peer` `spec.description` **won’t** fire — change `peerAS`/`importPolicies` (careful) or create a unused test peer |
| Compliance | Edit `NTPClient` servers or apply a Configlet labelled `eda.nokia.com/compliance=true` |
| Policy | Edit a lab Policy `spec.statements` (copy first; lint rejects `defaultAction: Accept`) |
| Fabric | Change `pod-1` `spec.leafs` selector (can drop leaves — use a no-op equivalent or demo NS) |
| QoS | Create a lab `Queue` / `IngressPolicy` |
| Closed-loop | Apply a Configlet with label `eda.nokia.com/closed-loop=true` |
| L3VPN | Edit a `RouterInterconnect` `nodeSelectors` or a VNET `Router` RT |
| Drain then edge | Create a Drain on one leaf’s DefaultRouter; members shut **after** commit. Delete the Drain to undrain then restore |

Do **not** fire fabric expansion or peer onboard against live DCI WAN peers unless you mean it. Policy lint **will** fail CRs whose `defaultAction` is Accept.

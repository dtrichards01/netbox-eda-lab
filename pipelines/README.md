# EDA pipelines and Discord YAML (lab)

Canonical write-up for Discord/Slack is **[eda-discord](https://github.com/dtrichards01/eda-discord)** (`Documents/eda-discord`, EDA-CHAT-TN-001). Lab copies of YAML remain here for convenience.

| Document | Path |
|----------|------|
| **PipelineDefinitions + examples** | [`docs/EDA-PipelineDefinitions-Technical-Documentation.md`](../docs/EDA-PipelineDefinitions-Technical-Documentation.md) (EDA-PIPE-TD-001) |
| **When to use / branch vs main** | Same doc **[§10](../docs/EDA-PipelineDefinitions-Technical-Documentation.md#10-when-to-use-and-when-to-use-a-branch)** |
| **Discord bot / Slack guidelines** | [`docs/EDA-Discord-Slack-Tech-Note.md`](../docs/EDA-Discord-Slack-Tech-Note.md) (lab copy; canonical in **eda-discord**) |

All custom `PipelineDefinition` CRs live in **`eda-system`** with **`spec.enabled: false`** until you turn one on. Discord webhook URIs and bot tokens are **not** in these files.

## Pipeline YAML

| File | Purpose |
|------|---------|
| `demo-vnet-isl-guard-v1.yaml` | VirtualNetwork change gated on ISL ping |
| `demo-fabric-isl-guard-v1.yaml` | Fabric overlay/underlay/leaf change gated on ISL ping |
| `demo-bdi-isl-guard-v1.yaml` | BridgeDomainInterconnect gated on ISL ping |
| `demo-edge-if-guard-v1.yaml` | Edge Interface enable/members gated on ISL ping |
| `demo-drain-isl-guard-v1.yaml` | Drain (traffic shift) gated on ISL ping |
| `leaf-maint-drain-isolate-v1.yaml` | Leaf NPP maintenance + Drain + MH isolate (`validation-suite`) |
| `validation-suite/` | GitOps validation pipelines including combined `val-drain-then-edge-v1` |
| `deployimage-gnoi-mh-tranche-v1.yaml` | gNOI OS upgrade + MH edge member drain (**not** for host CLAB `LoadImage`) |
| `deployimage-pipeline-mh-tranches.example.yaml` | Hardware-only `DeployImagePipeline` example |
| `rehearse-mh-edge.sh` | CLAB MH member down/up without gNOI |

```bash
edactl apply -f pipelines/demo-vnet-isl-guard-v1.yaml
edactl -n eda-system get pipelinedefinitions.core.eda.nokia.com
```

## Discord YAML

| File | Purpose |
|------|---------|
| `discord-bot-example.yaml` | Bot `eda-ops` + `/deviations` `/alarms` + Accept/Reject (`namespace: eda`) |
| `discord-deviation-actions.yaml` | Notifications + `/accept` `/reject` for `eda` and `clab-3-tier-leaf-spine-dcgw` |
| `discord-deviations-notifier.yaml` | Outbound `ClusterNotifier` (existing Discord webhook provider) |

Do not commit bot tokens or webhook URIs. After laptop reboot, Zscaler/Discord trust: `~/Projects/eda-mcp-client/scripts/fix_eda_proxy_ca_trust.sh`.

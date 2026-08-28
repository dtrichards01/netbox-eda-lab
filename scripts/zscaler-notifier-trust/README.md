# Zscaler trust injection for EDA Discord notifier

Lab-only. Used when Zscaler Internet Security MITMs `discord.com` and `eda-notifier` fails `x509: certificate signed by unknown authority`.

`eda-notifier` is a **derived EDA App**. The App controller reverts Deployment `SSL_CERT_FILE` in about three minutes. Do **not** patch that Deployment.

## What gets installed

| Object | Role |
|--------|------|
| ConfigMap `eda-zscaler-shadow-ca` | Zscaler PEMs; label `eda.nokia.com/shadow-ca=internal` so trust-manager merges into `eda-internal-trust-bundle` |
| MutatingWebhook `eda-zscaler-trust-webhook` | Injects `SSL_CERT_FILE` + `eda-external-proxy-trust-bundle` on **Pod CREATE** |
| Pod selector | `eda.nokia.com/app=eda-notifier` (not Deployment label `notifier`) |
| `failurePolicy` | `Ignore` — if the webhook is down **or not yet listening**, the pod starts stock and Discord fails TLS again |

Wait until logs show `listening :8443` **and** the MutatingWebhook `caBundle` is injected before deleting the notifier pod. `rollout status` alone is not enough (python3 apt + cert-manager CA inject).

## Apply

Prefer the full script (also refreshes AppStore/ASVR/NQL/Ask EDA CAs):

```bash
# WSL, context kind-eda-demo-wsl2
~/Projects/eda-mcp-client/scripts/fix_eda_proxy_ca_trust.sh
```

This directory is `scripts/zscaler-notifier-trust/` next to that script (also copied in `netbox-eda-lab/scripts/zscaler-notifier-trust/`).

Do not put Discord webhook URLs or tokens in git or chat.

## After laptop/kind reboot

Re-run the script. The webhook Deployment is not an EDA App, but kind recreate and CA rotation still need a re-apply.

#!/usr/bin/env bash
# Fix EDA outbound TLS when a corporate MITM proxy (Zscaler) intercepts
# github.com and platform pods do not trust the intercept CA.
#
# Patches (default): eda-appstore (Catalog git), eda-asvr (Artifact HTTP),
# eda-api (NQL embeddings → api.openai.com), eda-ai-engine (Ask EDA provider
# pings). ASVR empties its download cache on pod restart and re-fetches every
# GitHub Artifact — without this CA those all fail x509 even if catalogs were
# already fixed. NQL / Ask EDA fail the same x509 on LLM HTTPS.
#
# Discord (eda-notifier) is a derived App Deployment: the App controller
# reverts SSL_CERT_FILE in ~3 minutes. Do not rely on patching that Deployment.
# This script instead:
#   1) publishes Zscaler CAs as ConfigMap eda-zscaler-shadow-ca (label
#      eda.nokia.com/shadow-ca=internal) so trust-manager merges them into
#      eda-internal-trust-bundle (already mounted on notifier)
#   2) installs a mutating webhook that injects SSL_CERT_FILE + the merged
#      mozilla+Zscaler bundle on notifier Pod CREATE (survives App reconcile)
#
# Typical after laptop reboot / kind restart: ConfigMaps usually survive;
# platform Deployment env + volumeMount are gone (reconciled back to stock).
# Re-run this script. The webhook Deployment/CM also need re-apply if missing.
#
# Override targets: EDA_TRUST_TARGETS="eda-appstore:eda-appstore eda-asvr:eda-asvr eda-api:eda-api eda-ai-engine:eda-ai-engine"
set -euo pipefail

CTX="${KUBE_CONTEXT:-kind-eda-demo-wsl2}"
NS="${EDA_NS:-eda-system}"
DEPLOY="${EDA_APPSTORE_DEPLOY:-eda-appstore}"
CONTAINER="${EDA_APPSTORE_CONTAINER:-eda-appstore}"
# Space-separated deploy:container pairs to mount the bundle on.
TRUST_TARGETS="${EDA_TRUST_TARGETS:-eda-appstore:eda-appstore eda-asvr:eda-asvr eda-api:eda-api eda-ai-engine:eda-ai-engine}"
SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
WEBHOOK_DIR="${SCRIPT_DIR}/zscaler-notifier-trust"
SHADOW_CM="${EDA_ZSCALER_SHADOW_CM:-eda-zscaler-shadow-ca}"
CM_NAME="${EDA_TRUST_CM:-eda-external-proxy-trust-bundle}"
CM_KEY="trust-bundle.pem"
MOUNT_PATH="/etc/ssl/certs/external-proxy-trust.pem"
VOLUME_NAME="external-proxy-trust"
HOST="${TLS_PROBE_HOST:-github.com}"
KCTL=(kubectl --context "$CTX")

WORKDIR="$(mktemp -d /tmp/eda-proxy-ca.XXXXXX)"
cleanup() { rm -rf "$WORKDIR"; }
trap cleanup EXIT

log() { printf '[%s] %s\n' "$(date -Is)" "$*"; }
die() { log "ERROR: $*"; exit 1; }

patch_trust_deploy() {
  local deploy="$1" container="$2"
  log "Patching Deployment $deploy container=$container (mount + SSL_CERT_FILE + GIT_SSL_CAINFO)"
  local patch
  patch="$(cat <<EOF
{
  "spec": {
    "template": {
      "spec": {
        "containers": [
          {
            "name": "$container",
            "env": [
              {"name": "SSL_CERT_FILE", "value": "$MOUNT_PATH"},
              {"name": "GIT_SSL_CAINFO", "value": "$MOUNT_PATH"}
            ],
            "volumeMounts": [
              {
                "name": "$VOLUME_NAME",
                "mountPath": "$MOUNT_PATH",
                "subPath": "$CM_KEY",
                "readOnly": true
              }
            ]
          }
        ],
        "volumes": [
          {
            "name": "$VOLUME_NAME",
            "configMap": {
              "name": "$CM_NAME",
              "items": [{"key": "$CM_KEY", "path": "$CM_KEY"}]
            }
          }
        ]
      }
    }
  }
}
EOF
)"
  "${KCTL[@]}" patch deploy "$deploy" -n "$NS" --type strategic -p "$patch"
  log "Rollout restart + wait $deploy"
  "${KCTL[@]}" rollout restart deploy/"$deploy" -n "$NS"
  "${KCTL[@]}" rollout status deploy/"$deploy" -n "$NS" --timeout=180s
  "${KCTL[@]}" get deploy "$deploy" -n "$NS" -o jsonpath='{.spec.template.spec.containers[0].env}' ; echo
}

apply_zscaler_shadow_ca() {
  local extra="$1"
  [[ -s "$extra" ]] || die "zscaler extra PEM empty"
  log "Applying shadow CA ConfigMap $NS/$SHADOW_CM (trust-manager → eda-internal-trust-bundle)"
  "${KCTL[@]}" create configmap "$SHADOW_CM" -n "$NS" \
    --from-file="shadow-trust-bundle.pem=$extra" \
    --dry-run=client -o yaml | "${KCTL[@]}" apply -f -
  "${KCTL[@]}" label configmap "$SHADOW_CM" -n "$NS" \
    "eda.nokia.com/shadow-ca=internal" --overwrite
  local n=0 i
  for i in $(seq 1 20); do
    n="$("${KCTL[@]}" get cm eda-internal-trust-bundle -n "$NS" \
      -o jsonpath='{.data.trust-bundle\.pem}' 2>/dev/null | grep -c 'BEGIN CERTIFICATE' || true)"
    log "  internal trust-bundle certs=$n (poll $i)"
    [[ "$n" -ge 4 ]] && return 0
    sleep 2
  done
  log "WARN: internal bundle still has $n certs (want >=4 with Zscaler merged)"
}

apply_notifier_webhook() {
  [[ -d "$WEBHOOK_DIR" ]] || die "missing $WEBHOOK_DIR (webhook python + manifest)"
  [[ -f "$WEBHOOK_DIR/server.py" ]] || die "missing $WEBHOOK_DIR/server.py"
  [[ -f "$WEBHOOK_DIR/manifest.yaml" ]] || die "missing $WEBHOOK_DIR/manifest.yaml"
  log "Installing notifier Zscaler mutating webhook"
  "${KCTL[@]}" create configmap eda-zscaler-trust-webhook -n "$NS" \
    --from-file="server.py=$WEBHOOK_DIR/server.py" \
    --from-file="start.sh=$WEBHOOK_DIR/start.sh" \
    --dry-run=client -o yaml | "${KCTL[@]}" apply -f -
  "${KCTL[@]}" apply -f "$WEBHOOK_DIR/manifest.yaml"
  log "Waiting for webhook TLS secret"
  local i
  for i in $(seq 1 30); do
    if "${KCTL[@]}" get secret eda-zscaler-trust-webhook-tls -n "$NS" >/dev/null 2>&1; then
      break
    fi
    sleep 2
  done
  "${KCTL[@]}" get secret eda-zscaler-trust-webhook-tls -n "$NS" >/dev/null \
    || die "webhook TLS secret not issued (eda-webhook-issuer)"
  log "Rollout wait eda-zscaler-trust-webhook"
  "${KCTL[@]}" rollout status deploy/eda-zscaler-trust-webhook -n "$NS" --timeout=180s \
    || die "webhook deploy not ready (python3 apt install may have failed)"
  # failurePolicy=Ignore: if python is not yet serving, or cert-manager has not
  # injected caBundle, apiserver skips mutation and a stock notifier pod starts.
  log "Waiting until webhook logs 'listening :8443' and MutatingWebhook caBundle is set"
  local ready=0 i logs ca
  for i in $(seq 1 45); do
    logs="$("${KCTL[@]}" logs -n "$NS" deploy/eda-zscaler-trust-webhook --tail=40 2>/dev/null || true)"
    ca="$("${KCTL[@]}" get mutatingwebhookconfiguration eda-zscaler-trust-webhook \
      -o jsonpath='{.webhooks[0].clientConfig.caBundle}' 2>/dev/null || true)"
    if printf '%s' "$logs" | grep -q 'listening :8443' && [[ -n "$ca" ]]; then
      ready=1
      break
    fi
    sleep 2
  done
  [[ "$ready" -eq 1 ]] || die "webhook not listening or caBundle empty — recreating notifier now would Ignore-create a stock pod"
  log "Recreating eda-notifier pod so webhook injects SSL_CERT_FILE"
  "${KCTL[@]}" delete pod -n "$NS" -l eda.nokia.com/app=eda-notifier --wait=true
  "${KCTL[@]}" rollout status deploy/eda-notifier -n "$NS" --timeout=180s
}

log "context=$CTX ns=$NS ca-src=$DEPLOY targets=$TRUST_TARGETS probe=$HOST:443"

command -v kubectl >/dev/null || die "kubectl not found"
command -v openssl >/dev/null || die "openssl not found"
"${KCTL[@]}" get deploy "$DEPLOY" -n "$NS" >/dev/null || die "cannot get deploy $DEPLOY (needed for stock CA bundle)"

log "Confirming MITM intercept on $HOST:443"
ISSUER="$(echo | openssl s_client -connect "${HOST}:443" -servername "$HOST" 2>/dev/null | openssl x509 -noout -issuer || true)"
log "leaf issuer: $ISSUER"
echo | openssl s_client -showcerts -connect "${HOST}:443" -servername "$HOST" 2>/dev/null \
  | awk -v d="$WORKDIR" '
      /-----BEGIN CERTIFICATE-----/ {n++; f=sprintf("%s/chain-%02d.pem", d, n)}
      f {print > f}
      /-----END CERTIFICATE-----/ {f=""}
    '
CHAIN_COUNT="$(find "$WORKDIR" -name 'chain-*.pem' | wc -l | tr -d ' ')"
[[ "$CHAIN_COUNT" -ge 1 ]] || die "no certificates from s_client -showcerts"
log "extracted $CHAIN_COUNT cert(s) from TLS chain (leaf + intermediates)"

: > "$WORKDIR/zscaler-extra.pem"
# Skip leaf (01); keep remaining chain members (MITM intermediate/root).
for f in "$WORKDIR"/chain-*.pem; do
  base="$(basename "$f")"
  subj="$(openssl x509 -in "$f" -noout -subject 2>/dev/null || true)"
  iss="$(openssl x509 -in "$f" -noout -issuer 2>/dev/null || true)"
  log "chain $base  $subj  $iss"
  if [[ "$base" == "chain-01.pem" ]]; then
    continue
  fi
  cat "$f" >> "$WORKDIR/zscaler-extra.pem"
  printf '\n' >> "$WORKDIR/zscaler-extra.pem"
done

# Add Zscaler CAs from the WSL/host trust store (self-signed Root is not sent by MITM).
HOST_CA="/etc/ssl/certs/ca-certificates.crt"
if [[ -f "$HOST_CA" ]]; then
  log "scanning host $HOST_CA for Zscaler CA certs"
  python3 - "$HOST_CA" "$WORKDIR/zscaler-extra.pem" <<'PY'
import re, subprocess, sys
src, dst = sys.argv[1], sys.argv[2]
text = open(src, encoding="utf-8", errors="replace").read()
certs = re.findall(r"-----BEGIN CERTIFICATE-----.*?-----END CERTIFICATE-----", text, re.S)

def openssl_txt(pem, *args):
    p = subprocess.run(["openssl", "x509", "-noout", *args], input=pem, text=True, capture_output=True)
    return (p.stdout + p.stderr)

existing = open(dst, encoding="utf-8", errors="replace").read()
added = 0
with open(dst, "a", encoding="utf-8") as out:
    for pem in certs:
        blob = openssl_txt(pem, "-subject", "-issuer", "-ext", "basicConstraints").lower()
        if "zscaler" not in blob:
            continue
        subj = openssl_txt(pem, "-subject").strip()
        # Skip intercepted server/leaf certs accidentally present in the host store.
        if "cn = *." in subj.lower() or "cn=*." in subj.lower().replace(" ", ""):
            print(" skip leaf-like", subj)
            continue
        if pem.strip() in existing:
            continue
        # Prefer CA certs; still keep self-signed Zscaler Root even if ext parse is noisy.
        is_ca = "ca:true" in blob.replace(" ", "")
        is_self = openssl_txt(pem, "-subject").strip() == openssl_txt(pem, "-issuer").replace("issuer=", "subject=", 1).strip()
        if not (is_ca or is_self or "root ca" in subj.lower()):
            print(" skip non-ca", subj)
            continue
        out.write(pem + "\n")
        existing += pem
        added += 1
        print(" host-add", subj)
print(f"host store zscaler ca certs added: {added}")
PY
fi

[[ -s "$WORKDIR/zscaler-extra.pem" ]] || die "failed to extract Zscaler/MITM CA certs"

log "Copying stock CA bundle from $DEPLOY pod"
"${KCTL[@]}" exec -n "$NS" "deploy/$DEPLOY" -c "$CONTAINER" -- \
  cat /etc/ssl/certs/ca-certificates.crt > "$WORKDIR/ca-certificates.crt"
[[ -s "$WORKDIR/ca-certificates.crt" ]] || die "empty ca-certificates.crt from pod"

python3 - "$WORKDIR/ca-certificates.crt" "$WORKDIR/zscaler-extra.pem" "$WORKDIR/merged.pem" <<'PY'
import re, subprocess, sys
base_path, extra_path, out_path = sys.argv[1], sys.argv[2], sys.argv[3]

def split_pems(path):
    text = open(path, encoding="utf-8", errors="replace").read()
    return re.findall(r"-----BEGIN CERTIFICATE-----.*?-----END CERTIFICATE-----", text, re.S)

def subj(pem):
    p = subprocess.run(["openssl","x509","-noout","-subject"],
                       input=pem, text=True, capture_output=True)
    return p.stdout.strip()

extras = split_pems(extra_path)
# Dedup extras by subject
seen = set()
uniq = []
for p in extras:
    s = subj(p)
    if s in seen:
        continue
    seen.add(s)
    uniq.append(p)
extras = uniq
extra_subjs = {subj(p) for p in extras}
kept = []
dropped = 0
for pem in split_pems(base_path):
    s = subj(pem)
    if s in extra_subjs or "zscaler" in s.lower():
        dropped += 1
        continue
    kept.append(pem)
open(out_path, "w").write("\n".join(kept + extras) + "\n")
print(f"merged: kept={len(kept)} dropped_old_zscaler={dropped} appended={len(extras)}")
for p in extras:
    print(" appended", subj(p))
PY

[[ -s "$WORKDIR/merged.pem" ]] || die "merged bundle empty"
CERTS="$(grep -c 'BEGIN CERTIFICATE' "$WORKDIR/merged.pem" || true)"
log "merged bundle certs=$CERTS"

log "Applying ConfigMap $NS/$CM_NAME"
"${KCTL[@]}" create configmap "$CM_NAME" -n "$NS" \
  --from-file="$CM_KEY=$WORKDIR/merged.pem" \
  --dry-run=client -o yaml | "${KCTL[@]}" apply -f -

apply_zscaler_shadow_ca "$WORKDIR/zscaler-extra.pem"

FAIL=0
if [[ "${EDA_SKIP_NOTIFIER_WEBHOOK:-0}" != "1" ]]; then
  apply_notifier_webhook || FAIL=1
fi
for pair in $TRUST_TARGETS; do
  deploy="${pair%%:*}"
  container="${pair##*:}"
  "${KCTL[@]}" get deploy "$deploy" -n "$NS" >/dev/null || die "cannot get deploy $deploy"
  patch_trust_deploy "$deploy" "$container"
done

log "Verify patched pods"
"${KCTL[@]}" get pods -n "$NS" -l eda.nokia.com/app=appstore -o wide
"${KCTL[@]}" get pods -n "$NS" -l eda.nokia.com/app=artifactserver -o wide

need_catalogs=0
need_asvr=0
case " $TRUST_TARGETS " in
  *" eda-appstore:"*|*"eda-appstore:"*) need_catalogs=1 ;;
esac
case " $TRUST_TARGETS " in
  *" eda-asvr:"*|*"eda-asvr:"*) need_asvr=1 ;;
esac

if [[ "$need_catalogs" -eq 1 ]]; then
  log "Annotate catalogs to force refresh"
  TS="$(date +%s)"
  "${KCTL[@]}" get catalogs -A -o json | jq -r '.items[] | "\(.metadata.namespace) \(.metadata.name)"' \
    | while read -r cns cname; do
        [[ -n "$cname" ]] || continue
        log "  annotate $cns/$cname refresh-ts=$TS"
        "${KCTL[@]}" annotate catalog "$cname" -n "$cns" "refresh-ts=$TS" --overwrite
      done

  log "Waiting for GitHub catalogs to become operational (skipTLSVerify unchanged)"
  catalog_ok=0
  for i in $(seq 1 36); do
    echo "poll ${i}"
    "${KCTL[@]}" get catalogs -A
    builtin_ok="$("${KCTL[@]}" get catalog eda-catalog-builtin-apps -n "$NS" -o jsonpath='{.status.operational}' 2>/dev/null || true)"
    lab_ok="$("${KCTL[@]}" get catalog eda-lab-catalog -n "$NS" -o jsonpath='{.status.operational}' 2>/dev/null || true)"
    if [[ "$builtin_ok" == "true" && "$lab_ok" == "true" ]]; then
      log "SUCCESS: eda-catalog-builtin-apps and eda-lab-catalog operational=true"
      "${KCTL[@]}" get catalogs -A -o json | jq '.items[] | {name:.metadata.name, op:.status.operational, skip:.spec.skipTLSVerify, error:.status.error, last:.status.lastRefreshTime}'
      catalog_ok=1
      break
    fi
    sleep 5
  done
  if [[ "$catalog_ok" -ne 1 ]]; then
    log "TIMEOUT waiting for catalogs; dumping status"
    "${KCTL[@]}" get catalogs -A
    "${KCTL[@]}" get catalogs -A -o json | jq '.items[] | {name:.metadata.name, op:.status.operational, skip:.spec.skipTLSVerify, error:.status.error, last:.status.lastRefreshTime}'
    FAIL=1
  fi
fi

if [[ "$need_asvr" -eq 1 ]]; then
  log "Waiting for eda-asvr GitHub Artifact downloads (x509 = still unpatched / MITM untrusted)"
  asvr_ok=0
  for i in $(seq 1 24); do
    echo "asvr poll ${i}"
    sleep 5
    ssl="$("${KCTL[@]}" exec -n "$NS" deploy/eda-asvr -c eda-asvr -- printenv SSL_CERT_FILE 2>/dev/null || true)"
    if [[ "$ssl" != "$MOUNT_PATH" ]]; then
      log "  SSL_CERT_FILE not set on eda-asvr yet (got '${ssl:-empty}')"
      continue
    fi
    logs="$("${KCTL[@]}" logs -n "$NS" deploy/eda-asvr --since=40s 2>/dev/null || true)"
    if echo "$logs" | grep -q 'unknown authority'; then
      log "  still seeing x509 on Artifact HTTP downloads"
      continue
    fi
    if echo "$logs" | grep -q 'HTTPDownloadFailed'; then
      log "  HTTPDownloadFailed without x509 — dumping last lines"
      echo "$logs" | tail -n 20
      continue
    fi
    log "SUCCESS: eda-asvr logs show no x509 / HTTPDownloadFailed in last 40s"
    asvr_ok=1
    break
  done
  if [[ "$asvr_ok" -ne 1 ]]; then
    log "TIMEOUT: eda-asvr still failing GitHub downloads"
    "${KCTL[@]}" logs -n "$NS" deploy/eda-asvr --tail=40
    FAIL=1
  fi
fi

if [[ "${EDA_SKIP_NOTIFIER_WEBHOOK:-0}" != "1" ]]; then
  log "Verify eda-notifier SSL_CERT_FILE injection + discord.com (Zscaler MITM)"
  ssl="$("${KCTL[@]}" exec -n "$NS" deploy/eda-notifier -c eda-notifier -- printenv SSL_CERT_FILE 2>/dev/null || true)"
  if [[ "$ssl" != "$MOUNT_PATH" ]]; then
    log "  SSL_CERT_FILE not set on eda-notifier (got '${ssl:-empty}') — webhook did not inject"
    FAIL=1
  else
    log "  SSL_CERT_FILE=$ssl"
    wrc="$("${KCTL[@]}" exec -n "$NS" deploy/eda-notifier -c eda-notifier -- \
      sh -c "SSL_CERT_FILE=$MOUNT_PATH wget -q -O /dev/null https://discord.com/ && echo 0 || echo 1" \
      2>/dev/null | tail -n 1 || true)"
    if [[ "$wrc" == "0" ]]; then
      log "SUCCESS: eda-notifier wget https://discord.com with injected CA bundle"
    else
      log "WARN: wget discord.com failed rc='${wrc:-empty}' (Go still uses SSL_CERT_FILE if set)"
    fi
  fi
fi

if [[ "$FAIL" -eq 0 ]]; then
  log "DONE: trust bundle mounted on: $TRUST_TARGETS"
  exit 0
fi
exit 1
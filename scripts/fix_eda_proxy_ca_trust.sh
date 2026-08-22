#!/usr/bin/env bash
# Fix EDA AppStore catalog TLS when a corporate MITM proxy (Zscaler) intercepts
# github.com and the eda-appstore pod does not trust the intercept CA.
#
# Typical after laptop reboot / kind restart: ConfigMap may still exist, but the
# Deployment env + volumeMount are gone (reconciled back to stock spec).
set -euo pipefail

CTX="${KUBE_CONTEXT:-kind-eda-demo-wsl2}"
NS="${EDA_NS:-eda-system}"
DEPLOY="${EDA_APPSTORE_DEPLOY:-eda-appstore}"
CONTAINER="${EDA_APPSTORE_CONTAINER:-eda-appstore}"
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

log "context=$CTX ns=$NS deploy=$DEPLOY probe=$HOST:443"

command -v kubectl >/dev/null || die "kubectl not found"
command -v openssl >/dev/null || die "openssl not found"
"${KCTL[@]}" get deploy "$DEPLOY" -n "$NS" >/dev/null || die "cannot get deploy $DEPLOY"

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

log "Patching Deployment $DEPLOY (mount + SSL_CERT_FILE + GIT_SSL_CAINFO)"
PATCH="$(cat <<EOF
{
  "spec": {
    "template": {
      "spec": {
        "containers": [
          {
            "name": "$CONTAINER",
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
"${KCTL[@]}" patch deploy "$DEPLOY" -n "$NS" --type strategic -p "$PATCH"

log "Rollout restart + wait"
"${KCTL[@]}" rollout restart deploy/"$DEPLOY" -n "$NS"
"${KCTL[@]}" rollout status deploy/"$DEPLOY" -n "$NS" --timeout=180s

log "Verify env + mount in live pod"
"${KCTL[@]}" get deploy "$DEPLOY" -n "$NS" -o jsonpath='{.spec.template.spec.containers[0].env}' ; echo
"${KCTL[@]}" get pods -n "$NS" -l eda.nokia.com/app=appstore -o wide

log "Annotate catalogs to force refresh"
TS="$(date +%s)"
"${KCTL[@]}" get catalogs -A -o json | jq -r '.items[] | "\(.metadata.namespace) \(.metadata.name)"' \
  | while read -r cns cname; do
      [[ -n "$cname" ]] || continue
      log "  annotate $cns/$cname refresh-ts=$TS"
      "${KCTL[@]}" annotate catalog "$cname" -n "$cns" "refresh-ts=$TS" --overwrite
    done

log "Waiting for GitHub catalogs to become operational (skipTLSVerify unchanged)"
for i in $(seq 1 36); do
  echo "poll ${i}"
  "${KCTL[@]}" get catalogs -A
  builtin_ok="$("${KCTL[@]}" get catalog eda-catalog-builtin-apps -n "$NS" -o jsonpath='{.status.operational}')"
  lab_ok="$("${KCTL[@]}" get catalog eda-lab-catalog -n "$NS" -o jsonpath='{.status.operational}')"
  if [[ "$builtin_ok" == "true" && "$lab_ok" == "true" ]]; then
    log "SUCCESS: eda-catalog-builtin-apps and eda-lab-catalog operational=true"
    "${KCTL[@]}" get catalogs -A -o json | jq '.items[] | {name:.metadata.name, op:.status.operational, skip:.spec.skipTLSVerify, error:.status.error, last:.status.lastRefreshTime}'
    exit 0
  fi
  sleep 5
done

log "TIMEOUT waiting for catalogs; dumping status"
"${KCTL[@]}" get catalogs -A
"${KCTL[@]}" get catalogs -A -o json | jq '.items[] | {name:.metadata.name, op:.status.operational, skip:.spec.skipTLSVerify, error:.status.error, last:.status.lastRefreshTime}'
exit 1
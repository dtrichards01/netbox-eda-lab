#!/usr/bin/env bash
# Scan every image running in a Kind EDA cluster (plus host SR Linux images) for PHP.
# Usage: _php_scan_images.sh <kube-context> <kind-node-container>
set -uo pipefail

CTX="${1:-kind-eda-demo-26-8-2}"
NODE="${2:-eda-demo-26-8-2-control-plane}"
OUT="$HOME/php-scan-$(date +%Y%m%d-%H%M)"
TRIVY_IMG="aquasec/trivy:latest"
CACHE="$HOME/.cache/trivy"
mkdir -p "$OUT" "$CACHE"

PHP_FILE_RE='(^|/)(php[0-9.]*|php-fpm[0-9.]*|php-cgi[0-9.]*|frankenphp|lsphp[0-9]*|libphp[0-9.]*\.so|mod_php[0-9]*\.so)$'

kubectl --context "$CTX" get pods -A \
  -o jsonpath='{range .items[*]}{range .spec.initContainers[*]}{.image}{"\n"}{end}{range .spec.containers[*]}{.image}{"\n"}{end}{end}' \
  | sort -u > "$OUT/k8s-images.txt"
if [ "${SKIP_HOST:-0}" = 1 ]; then : > "$OUT/host-srl-images.txt"; else
  docker ps --format '{{.Image}}' | grep -Ei 'srlinux|srl' | sort -u > "$OUT/host-srl-images.txt"; fi

echo "k8s images: $(wc -l < "$OUT/k8s-images.txt")  host SRL images: $(wc -l < "$OUT/host-srl-images.txt")"
docker pull -q "$TRIVY_IMG" >/dev/null || { echo "cannot pull $TRIVY_IMG"; exit 1; }

printf '%s\t%s\t%s\t%s\n' IMAGE SOURCE PHP_PACKAGES PHP_FILES > "$OUT/summary.tsv"

scan_loaded() {  # $1 = image ref present in host docker, $2 = source label
  local img="$1" src="$2" safe pkgs files cid
  safe=$(echo "$img" | tr '/:@' '___')
  docker run --rm -v /var/run/docker.sock:/var/run/docker.sock -v "$CACHE":/root/.cache/trivy \
    "$TRIVY_IMG" image --quiet --format cyclonedx --skip-db-update --skip-java-db-update "$img" \
    > "$OUT/$safe.cdx.json" 2> "$OUT/$safe.trivy.err"
  pkgs=$(python3 - "$OUT/$safe.cdx.json" <<'PY'
import json, sys
try:
    d = json.load(open(sys.argv[1]))
except Exception:
    print("TRIVY-ERROR"); sys.exit()
comps = d.get("components") or []
hits = sorted({f"{c.get('name')}@{c.get('version')}" for c in comps
               if c.get("type") == "library" and "php" in (c.get("name") or "").lower()})
print((",".join(hits) or "none") + f" ({sum(c.get('type') == 'library' for c in comps)} pkgs)")
PY
)
  cid=$(docker create "$img" /bin/true 2>/dev/null || docker create --entrypoint /bin/true "$img")
  files=$(docker export "$cid" | tar -t 2>/dev/null | grep -E "$PHP_FILE_RE" | tr '\n' ',' | sed 's/,$//')
  docker rm -f "$cid" >/dev/null
  printf '%s\t%s\t%s\t%s\n' "$img" "$src" "$pkgs" "${files:-none}" | tee -a "$OUT/summary.tsv"
}

while read -r img; do
  [ -z "$img" ] && continue
  already=0; docker image inspect "$img" >/dev/null 2>&1 && already=1
  # Kind's containerd discards compressed layers after unpack, so `ctr export` fails; pull from the registry instead.
  if [ $already -eq 0 ]; then
    docker pull -q --platform linux/amd64 "$img" >/dev/null 2>&1
    if ! docker image inspect "$img" >/dev/null 2>&1; then
      printf '%s\t%s\t%s\t%s\n' "$img" k8s PULL-FAILED PULL-FAILED | tee -a "$OUT/summary.tsv"; continue
    fi
  fi
  scan_loaded "$img" k8s
  [ $already -eq 0 ] && docker rmi -f "$img" >/dev/null 2>&1
done < "$OUT/k8s-images.txt"

while read -r img; do
  [ -n "$img" ] && scan_loaded "$img" host-clab
done < "$OUT/host-srl-images.txt"

echo; echo "Results: $OUT/summary.tsv"
awk -F'\t' 'NR>1 && ($3 !~ /^none / || $4!="none")' "$OUT/summary.tsv" | sed 's/^/FLAG: /'

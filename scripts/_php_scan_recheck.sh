#!/usr/bin/env bash
# Recheck images whose Trivy SBOM failed (Java DB unavailable): offline Trivy + direct OS package query.
set -uo pipefail
for img in ghcr.io/nokia-eda/core/eda-keycloak:26.8.2 ghcr.io/nokia-eda/core/eda-toolbox:26.8.2; do
  echo "== $img"
  docker pull -q --platform linux/amd64 "$img" >/dev/null
  docker run --rm -v /var/run/docker.sock:/var/run/docker.sock aquasec/trivy:latest image --quiet \
    --format cyclonedx --skip-db-update --offline-scan --skip-files '**/*.jar' --skip-dirs /opt/keycloak/lib "$img" \
    2>/tmp/recheck.err | python3 -c '
import json, sys
try:
    c = json.load(sys.stdin).get("components") or []
except Exception:
    print("trivy: ERROR"); sys.exit()
libs = [x for x in c if x.get("type") == "library"]
hits = ["%s@%s" % (x.get("name"), x.get("version")) for x in libs if "php" in (x.get("name") or "").lower()]
print("trivy: %d pkgs, php hits: %s" % (len(libs), hits or "none"))'
  tail -1 /tmp/recheck.err | grep -i fatal
  docker run --rm --entrypoint sh "$img" -c '
    (command -v dpkg >/dev/null && echo "dpkg php: $(dpkg -l 2>/dev/null | grep -ci php)");
    (command -v rpm  >/dev/null && echo "rpm php: $(rpm -qa 2>/dev/null | grep -ci php)");
    (command -v apk  >/dev/null && echo "apk php: $(apk info 2>/dev/null | grep -ci php)");
    echo "php on PATH: $(command -v php php-fpm php-cgi 2>/dev/null || echo none)"' 2>&1 | sed 's/^/  /'
  docker rmi -f "$img" >/dev/null 2>&1
done

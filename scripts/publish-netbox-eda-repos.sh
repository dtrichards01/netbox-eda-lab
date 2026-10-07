#!/usr/bin/env bash
# Publish sanitized NetBox-EDA materials to the public integration repo.
# Source of truth: Documents/netbox-eda-lab (this directory's parent).
set -euo pipefail

LAB_ROOT=/mnt/c/Users/darrenri/Documents/netbox-eda-lab
PUBLIC_ROOT=/mnt/c/Users/darrenri/netbox-eda-integration
DOC="$LAB_ROOT/docs/NetBox-EDA-Technical-Documentation.md"
PUBLIC_DOC_BASE=NetBox-EDA-Technical-Documentation-public-v1.1
PUBLIC_DOC_DOCX="$LAB_ROOT/docs/${PUBLIC_DOC_BASE}.docx"
SUPERSEDED_PUBLIC_BASES=(NetBox-EDA-Technical-Documentation-public-v1)
TMP_PUBLIC_MD=$(mktemp)

ESSENTIAL_SCRIPTS=(
  nb-seed-eda-catalog.py
  nb-fix-platforms.py
  nb-run-seed-catalog.sh
  nb-test-fabric-dc2.py
  nb-setup-fabric-dc2-prereqs.py
  nb-test-allocation-pools-fabric-dc2.py
  nb-test-allocation-pools-clab3tier.py
  run-mode-b-fabric-dc2.sh
  setup-allocations-both-namespaces.sh
  verify-allocations-both.sh
  verify-fabric-dc2-final.sh
)

ESSENTIAL_MANIFESTS=(
  instance-fabric-dc2.yaml
  applytopology-fabric-dc2.yaml
  allocations-fabric-dc2.yaml
  allocations-clab-3-tier-leaf-spine-dcgw.yaml
  applyallocation-refresh-fabric-dc2-asn.yaml
)

mkdir -p "$PUBLIC_ROOT"/{docs,scripts,manifests}

for f in "${ESSENTIAL_SCRIPTS[@]}"; do
  cp "$LAB_ROOT/scripts/$f" "$PUBLIC_ROOT/scripts/"
done
for f in "${ESSENTIAL_MANIFESTS[@]}"; do
  cp "$LAB_ROOT/manifests/$f" "$PUBLIC_ROOT/manifests/"
done

# Strip local machine paths from anything leaving the private lab repo.
sanitize() {
  sed \
    -e 's|C:\\\\Users\\\\darrenri\\\\Documents\\\\netbox-eda-lab|./scripts|g' \
    -e 's|C:\\\\Users\\\\darrenri\\\\Documents|./scripts|g' \
    -e 's|C:/Users/darrenri/Documents/netbox-eda-lab|./scripts|g' \
    -e 's|C:/Users/darrenri/Documents|./scripts|g' \
    -e 's|/mnt/c/Users/darrenri/Documents/netbox-eda-lab|./scripts|g' \
    -e 's|/mnt/c/Users/darrenri/Documents|./scripts|g' \
    -e 's|/mnt/c/Users/darrenri/AppData/Local/Temp|./manifests|g' \
    -e 's|C:\\\\Users\\\\darrenri\\\\AppData\\\\Local\\\\Temp|./manifests|g'
}

# Full technical documentation.
sanitize < "$DOC" > "$PUBLIC_ROOT/docs/NetBox-EDA-Technical-Documentation.md"

# Public summary. Word is the master; the markdown rendition exists so the document
# is readable on GitHub, and the .docx ships so reviewers can comment in Word.
if [[ -f "$PUBLIC_DOC_DOCX" ]]; then
  cp -f "$PUBLIC_DOC_DOCX" "$PUBLIC_ROOT/docs/$(basename "$PUBLIC_DOC_DOCX")"
  if command -v pandoc >/dev/null 2>&1; then
    pandoc -f docx -t gfm --wrap=none "$PUBLIC_DOC_DOCX" -o "$TMP_PUBLIC_MD"
    sanitize < "$TMP_PUBLIC_MD" > "$PUBLIC_ROOT/docs/${PUBLIC_DOC_BASE}.md"
    rm -f "$TMP_PUBLIC_MD"
  else
    echo "WARNING: pandoc not found — shipped the .docx but could not refresh ${PUBLIC_DOC_BASE}.md" >&2
  fi
  for old in "${SUPERSEDED_PUBLIC_BASES[@]}"; do
    rm -f "$PUBLIC_ROOT/docs/${old}.docx" "$PUBLIC_ROOT/docs/${old}.md"
  done
else
  echo "WARNING: $PUBLIC_DOC_DOCX not found — public summary not published" >&2
fi

cp -f "$LAB_ROOT/docs/CHANGELOG.md" "$PUBLIC_ROOT/docs/CHANGELOG.md" 2>/dev/null || true

for f in "$PUBLIC_ROOT/scripts"/*.sh; do
  sed -i \
    -e 's|/mnt/c/Users/darrenri/Documents/netbox-eda-lab|$(dirname "$0")|g' \
    -e 's|/mnt/c/Users/darrenri/Documents|$(dirname "$0")|g' \
    -e 's|/mnt/c/Users/darrenri/AppData/Local/Temp|${TMPDIR:-/tmp}|g' \
    "$f"
done

# Nothing leaving the lab may carry a local machine path.
if grep -rn -I -i 'darrenri\|/mnt/c/\|OneDrive\|/home/clab' "$PUBLIC_ROOT/scripts" "$PUBLIC_ROOT/manifests" "$PUBLIC_ROOT/docs" 2>/dev/null; then
  echo "ERROR: local machine paths above survived sanitization — fix before committing" >&2
  exit 1
fi

echo "Synced lab → $PUBLIC_ROOT"
echo "Review, then: cd $PUBLIC_ROOT && git add -A && git status"

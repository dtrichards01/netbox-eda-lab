#!/usr/bin/env bash
set -euo pipefail
POD=$(kubectl get pod -n netbox -l app.kubernetes.io/name=netbox -o jsonpath='{.items[0].metadata.name}')
kubectl cp /mnt/c/Users/darrenri/Documents/check-netbox-allocations.py "netbox/${POD}:/tmp/check-netbox-allocations.py"
kubectl exec -n netbox "$POD" -- python /opt/netbox/netbox/manage.py shell -c 'exec(open("/tmp/check-netbox-allocations.py").read())'

echo "=== fabric-dc2 allocations ==="
kubectl get allocation -n fabric-dc2 -o custom-columns=NAME:.metadata.name,TYPE:.spec.type,PREFIX:.status.matchedPrefixes,VLAN:.status.matchedVlanGroups,ASN:.status.matchedAsnRanges

echo "=== clab-3-tier allocations ==="
kubectl get allocation -n clab-3-tier-leaf-spine-dcgw 2>&1 || true

echo "=== clab-3-tier EDA nb-* pools ==="
kubectl get indexallocationpools,ipallocationpools,subnetallocationpools,ipinsubnetallocationpools -n clab-3-tier-leaf-spine-dcgw 2>/dev/null | grep '^nb-' || echo "(none)"

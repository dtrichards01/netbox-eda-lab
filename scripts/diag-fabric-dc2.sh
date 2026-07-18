#!/usr/bin/env bash
set -euo pipefail
NS="fabric-dc2"
API=$(kubectl get secret netbox-api-token -n "$NS" -o jsonpath='{.data.apiToken}' | base64 -d)

echo "=== Instance ==="
kubectl get instance.netbox.eda.nokia.com netbox -n "$NS" -o yaml | tail -20

echo "=== ApplyTopology ==="
kubectl get applytopology import-fabric-dc2 -n "$NS" -o yaml

echo "=== NetBox API tag queries (from netbox pod) ==="
kubectl exec -n netbox deploy/netbox -c netbox -- curl -sS \
  -H "Authorization: Token ${API}" \
  "http://127.0.0.1:8080/api/ipam/prefixes/?tag=eda-fabric-dc2-systemip" | python3 -c "import sys,json; d=json.load(sys.stdin); print('systemip count', d.get('count'))"

kubectl exec -n netbox deploy/netbox -c netbox -- curl -sS \
  -H "Authorization: Token ${API}" \
  "http://127.0.0.1:8080/api/ipam/vlan-groups/?tag=eda-fabric-dc2-vlan" | python3 -c "import sys,json; d=json.load(sys.stdin); print('vlan count', d.get('count'))"

kubectl exec -n netbox deploy/netbox -c netbox -- curl -sS \
  -H "Authorization: Token ${API}" \
  "http://127.0.0.1:8080/api/dcim/devices/?site=fabric-dc2&platform=srl" | python3 -c "import sys,json; d=json.load(sys.stdin); print('srl devices', d.get('count'))"

echo "=== Workflow pods ==="
kubectl get pods -n "$NS" 2>/dev/null || true
kubectl get pods -A 2>/dev/null | grep -i workflow | head -10 || true

echo "=== eda-netbox applytopology logs ==="
kubectl logs -n eda-system deploy/eda-netbox --since=30m 2>&1 | grep -iE 'applytopology|import-fabric|topology.*fabric' | tail -30 || true

#!/usr/bin/env bash
set -euo pipefail
API=$(kubectl get secret netbox-api-token -n fabric-dc2 -o jsonpath='{.data.apiToken}' | base64 -d)
echo "=== Prefixes tagged eda-fabric-dc2-systemip ==="
curl -sS -H "Authorization: Token $API" -H "Accept: application/json" \
  "http://localhost:8081/api/ipam/prefixes/?tag=eda-fabric-dc2-systemip" | python3 -m json.tool | head -30
echo "=== VLAN groups tagged ==="
curl -sS -H "Authorization: Token $API" \
  "http://localhost:8081/api/ipam/vlan-groups/?tag=eda-fabric-dc2-vlan" | python3 -m json.tool | head -20
echo "=== Devices at fabric-dc2 ==="
curl -sS -H "Authorization: Token $API" \
  "http://localhost:8081/api/dcim/devices/?site=fabric-dc2&limit=3" | python3 -c "import sys,json; d=json.load(sys.stdin); print('count', d.get('count')); [print(x['name'], x.get('platform')) for x in d.get('results',[])]"

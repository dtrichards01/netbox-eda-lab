#!/usr/bin/env bash
# Finish Mode B — allocations + verify ApplyTopology
set -euo pipefail
DOC_DIR="/mnt/c/Users/darrenri/Documents"
NS="fabric-dc2"
POD=$(kubectl get pod -n netbox -l app.kubernetes.io/name=netbox -o jsonpath='{.items[0].metadata.name}')

echo "=== Wait for ApplyTopology ==="
for i in $(seq 1 24); do
  STATE=$(kubectl get applytopology import-fabric-dc2 -n "$NS" -o jsonpath='{.metadata.annotations.workflows\.core\.eda\.nokia\.com/state}' 2>/dev/null || echo "")
  TN=$(kubectl get toponodes -n "$NS" --no-headers 2>/dev/null | wc -l)
  echo "  state=$STATE toponodes=$TN (attempt $i)"
  [[ "$STATE" == "Completed" || "$TN" -ge 6 ]] && break
  sleep 10
done
kubectl get toponodes -n "$NS"
kubectl get topolinks -n "$NS"

echo "=== Allocation pools (§5.7) ==="
kubectl cp "$DOC_DIR/nb-test-allocation-pools-fabric-dc2.py" "netbox/${POD}:/tmp/nb-test-allocation-pools-fabric-dc2.py"
kubectl exec -n netbox "$POD" -- python /opt/netbox/netbox/manage.py shell -c 'exec(open("/tmp/nb-test-allocation-pools-fabric-dc2.py").read())'
kubectl apply -f "$DOC_DIR/allocations-fabric-dc2.yaml"
sleep 10
kubectl get allocation -n "$NS"
kubectl get indexallocationpools,ipallocationpools,subnetallocationpools,ipinsubnetallocationpools -n "$NS"

#!/usr/bin/env bash
set -euo pipefail
DOC=/mnt/c/Users/darrenri/Documents
NS=fabric-dc2
POD=$(kubectl get pod -n netbox -l app.kubernetes.io/name=netbox -o jsonpath='{.items[0].metadata.name}')

echo "=== Add site=fabric-dc2 tag to devices ==="
kubectl cp "$DOC/nb-add-site-tag-fabric-dc2.py" "netbox/${POD}:/tmp/nb-add-site-tag-fabric-dc2.py"
kubectl exec -n netbox "$POD" -- python /opt/netbox/netbox/manage.py shell -c 'exec(open("/tmp/nb-add-site-tag-fabric-dc2.py").read())'

echo "=== Re-import topology ==="
kubectl delete applytopology import-fabric-dc2 -n "$NS" --ignore-not-found
kubectl delete toponodes,topolinks --all -n "$NS" --ignore-not-found 2>/dev/null || true
sleep 3
kubectl apply -f "$DOC/applytopology-fabric-dc2.yaml"

for i in $(seq 1 24); do
  TN=$(kubectl get toponodes -n "$NS" --no-headers 2>/dev/null | wc -l)
  STATE=$(kubectl get applytopology import-fabric-dc2 -n "$NS" -o jsonpath='{.metadata.annotations.workflows\.core\.eda\.nokia\.com/state}' 2>/dev/null || echo "")
  echo "  attempt $i: state=$STATE toponodes=$TN"
  [[ "$STATE" == "Completed" && "$TN" -ge 6 ]] && break
  sleep 10
done

echo "=== TopoNode labels sample ==="
kubectl get toponode leaf-dc2-01 -n "$NS" -o jsonpath='{.metadata.labels}'; echo

echo "=== Reconcile ASN allocation ==="
kubectl delete applyallocation refresh-fabric-dc2-asn -n "$NS" --ignore-not-found
kubectl apply -f "$DOC/applyallocation-refresh-fabric-dc2-asn.yaml"
sleep 20

echo "=== Final status ==="
kubectl get toponodes,topolinks -n "$NS"
kubectl get allocation -n "$NS"
kubectl get allocation nb-fabric-dc2-asn-pool -n "$NS" -o yaml | tail -20
kubectl get indexallocationpools,ipallocationpools,subnetallocationpools,ipinsubnetallocationpools -n "$NS" | grep fabric

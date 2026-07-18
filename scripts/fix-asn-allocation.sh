#!/usr/bin/env bash
set -euo pipefail
DOC=/mnt/c/Users/darrenri/Documents
NS=fabric-dc2
POD=$(kubectl get pod -n netbox -l app.kubernetes.io/name=netbox -o jsonpath='{.items[0].metadata.name}')

run_py() {
  local script=$1
  kubectl cp "$DOC/$script" "netbox/${POD}:/tmp/$script"
  kubectl exec -n netbox "$POD" -- python /opt/netbox/netbox/manage.py shell -c "exec(open('/tmp/$script').read())"
}

run_py nb-activate-site-fabric-dc2.py
run_py nb-scope-asn-fabric-dc2.py

kubectl delete applyallocation refresh-fabric-dc2-asn -n "$NS" --ignore-not-found
kubectl apply -f "$DOC/applyallocation-refresh-fabric-dc2-asn.yaml"
sleep 25
kubectl get allocation nb-fabric-dc2-asn-pool -n "$NS" -o yaml
kubectl get indexallocationpool -n "$NS" | grep fabric

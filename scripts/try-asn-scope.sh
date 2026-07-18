#!/usr/bin/env bash
set -euo pipefail
DOC=/mnt/c/Users/darrenri/Documents
NS=fabric-dc2
POD=$(kubectl get pod -n netbox -l app.kubernetes.io/name=netbox -o jsonpath='{.items[0].metadata.name}')
kubectl cp "$DOC/nb-scope-asn-fabric-dc2.py" "netbox/${POD}:/tmp/nb-scope-asn-fabric-dc2.py"
kubectl exec -n netbox "$POD" -- python /opt/netbox/netbox/manage.py shell -c 'exec(open("/tmp/nb-scope-asn-fabric-dc2.py").read())'
kubectl delete applyallocation refresh-fabric-dc2-asn -n "$NS" --ignore-not-found
kubectl apply -f "$DOC/applyallocation-refresh-fabric-dc2-asn.yaml"
sleep 20
kubectl get allocation nb-fabric-dc2-asn-pool -n "$NS" -o yaml | tail -15

#!/usr/bin/env bash
set -euo pipefail
DOC=/mnt/c/Users/darrenri/Documents
POD=$(kubectl get pod -n netbox -l app.kubernetes.io/name=netbox -o jsonpath='{.items[0].metadata.name}')
kubectl cp "$DOC/nb-remove-source-tag-fabric-dc2.py" "netbox/${POD}:/tmp/nb-remove-source-tag-fabric-dc2.py"
kubectl exec -n netbox "$POD" -- python /opt/netbox/netbox/manage.py shell -c 'exec(open("/tmp/nb-remove-source-tag-fabric-dc2.py").read())'

#!/usr/bin/env bash
set -euo pipefail
DOC=/mnt/c/Users/darrenri/Documents
POD=$(kubectl get pod -n netbox -l app.kubernetes.io/name=netbox -o jsonpath='{.items[0].metadata.name}')
kubectl cp "$DOC/nb-check-site-sync.py" "netbox/${POD}:/tmp/nb-check-site-sync.py"
kubectl exec -n netbox "$POD" -- python /opt/netbox/netbox/manage.py shell -c 'exec(open("/tmp/nb-check-site-sync.py").read())'

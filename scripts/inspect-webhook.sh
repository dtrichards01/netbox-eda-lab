#!/usr/bin/env bash
set -euo pipefail
POD=$(kubectl get pod -n netbox -l app.kubernetes.io/name=netbox -o jsonpath='{.items[0].metadata.name}')
kubectl cp /mnt/c/Users/darrenri/Documents/nb-inspect-webhook-model.py "netbox/${POD}:/tmp/nb-inspect-webhook-model.py"
kubectl exec -n netbox "$POD" -- python /opt/netbox/netbox/manage.py shell -c 'exec(open("/tmp/nb-inspect-webhook-model.py").read())'

#!/usr/bin/env bash
POD=$(kubectl get pod -n netbox -l app.kubernetes.io/name=netbox -o jsonpath='{.items[0].metadata.name}')
kubectl cp /mnt/c/Users/darrenri/Documents/check-asn-scope.py "netbox/${POD}:/tmp/check-asn-scope.py"
kubectl exec -n netbox "$POD" -- python /opt/netbox/netbox/manage.py shell -c 'exec(open("/tmp/check-asn-scope.py").read())'

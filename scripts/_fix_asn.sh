#!/bin/bash
set -e
POD=netbox-79c48497f-ph4p8
kubectl cp /mnt/c/Users/darrenri/Documents/nb-activate-site-fabric-dc2.py netbox/$POD:/tmp/nb-activate-site.py -c netbox
kubectl exec -n netbox "$POD" -c netbox -- sh -c 'cd /opt/netbox/netbox && python manage.py shell -c "exec(open(\"/tmp/nb-activate-site.py\").read())"'
kubectl rollout restart deployment/eda-netbox -n eda-system
kubectl rollout status deployment/eda-netbox -n eda-system --timeout=180s
sleep 15
kubectl delete applyallocation refresh-fabric-dc2-asn -n fabric-dc2 --ignore-not-found --wait=true
kubectl apply -f /mnt/c/Users/darrenri/Documents/applyallocation-refresh-fabric-dc2-asn.yaml
sleep 20
kubectl get allocation nb-fabric-dc2-asn-pool -n fabric-dc2 -o yaml
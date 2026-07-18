#!/bin/bash
set -e
POD=netbox-79c48497f-ph4p8
kubectl cp /mnt/c/Users/darrenri/Documents/_patch_cables.py netbox/$POD:/tmp/_patch_cables.py -c netbox
kubectl exec -n netbox "$POD" -c netbox -- sh -c 'cd /opt/netbox/netbox && python manage.py shell -c "exec(open(\"/tmp/_patch_cables.py\").read())"'
kubectl exec -n netbox "$POD" -c netbox -- cat /tmp/cable_result.txt
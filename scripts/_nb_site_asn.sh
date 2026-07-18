#!/bin/bash
set -e
POD=netbox-79c48497f-ph4p8
for f in nb-add-site-tag-fabric-dc2.py nb-scope-asn-fabric-dc2.py nb-touch-site-fabric-dc2.py nb-verify-asn-fabric-dc2.py; do
  kubectl cp /mnt/c/Users/darrenri/Documents/$f netbox/$POD:/tmp/$f -c netbox
  echo "=== $f ==="
  kubectl exec -n netbox $POD -c netbox -- sh -c "cd /opt/netbox/netbox && python manage.py shell -c \"exec(open(\\\"/tmp/$f\\\").read())\""
done
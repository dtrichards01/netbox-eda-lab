#!/bin/bash
set -e
POD=netbox-79c48497f-ph4p8
kubectl exec -n netbox "$POD" -c netbox -- sh -c 'cd /opt/netbox/netbox && python manage.py shell -c "from dcim.models import Site; print(Site.objects.count())"'

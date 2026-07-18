"""Set ASN range scope to fabric-dc2 site."""
from ipam.models import ASNRange
from dcim.models import Site

site = Site.objects.get(name="fabric-dc2")
r = ASNRange.objects.get(name="fabric-dc2-asns")
r.scope = site
r.save()
print("scoped", r.name, "to", site.name)

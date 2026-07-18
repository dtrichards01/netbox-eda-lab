from ipam.models import ASNRange
from dcim.models import Site

r = ASNRange.objects.filter(name="fabric-dc2-asns").first()
site = Site.objects.filter(name="fabric-dc2").first()
print("site:", site, "id=", getattr(site, "id", None))
if r:
    print("asn_range:", r.name, r.start, r.end)
    print("tags:", list(r.tags.values_list("name", flat=True)))
    print("scope:", getattr(r, "scope", None))
    print("scope_type:", getattr(r, "scope_type", None))
else:
    print("asn_range: NOT FOUND")

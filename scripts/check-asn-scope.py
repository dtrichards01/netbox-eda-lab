from ipam.models import ASNRange
from dcim.models import Site

for name in ["fabric-dc2-asns", "clab3tier-asns"]:
    ar = ASNRange.objects.filter(name=name).first()
    if ar:
        sites = list(ar.sites.values_list("name", flat=True)) if hasattr(ar, "sites") else []
        scope = getattr(ar, "scope", None)
        print(f"{name}: start={ar.start} end={ar.end} tags={[t.name for t in ar.tags.all()]} sites={sites} scope={scope}")
    else:
        print(f"{name}: not found")

site = Site.objects.filter(name="fabric-dc2").first()
print(f"fabric-dc2 site id={site.id if site else None}")

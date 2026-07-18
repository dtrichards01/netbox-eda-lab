"""Add site=fabric-dc2 tag to devices; required for TopoNode site label and ASN sync."""
from dcim.models import Device, Site
from extras.models import Tag

SITE = "fabric-dc2"
site = Site.objects.get(name=SITE)

def kv_tag(kv: str):
    slug = kv.replace("=", "-").replace("/", "-").replace(".", "-").lower()[:100]
    tag, created = Tag.objects.get_or_create(name=kv, defaults={"slug": slug, "color": "9e9e9e"})
    return tag, created

site_tag, created = kv_tag(f"site={SITE}")
print(f"site tag created={created}")

for d in Device.objects.filter(site=site):
    tags = list(d.tags.all())
    if site_tag not in tags:
        tags.append(site_tag)
        d.tags.set(tags)
        print(f"added site tag to {d.name}")
    else:
        print(f"site tag already on {d.name}")

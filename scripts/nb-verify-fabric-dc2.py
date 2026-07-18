from dcim.models import Device, Site
from ipam.models import Prefix, VLANGroup, ASNRange
from extras.models import Tag, Webhook

site = Site.objects.get(name="fabric-dc2")
print("site", site.id, "tags", list(site.tags.values_list("name", flat=True)))
devs = Device.objects.filter(site=site)
print("devices", devs.count())
for d in devs[:3]:
    print(" ", d.name, "platform", d.platform, "tags", list(d.tags.values_list("name", flat=True)))

for p in Prefix.objects.filter(prefix__in=["10.0.1.0/24", "192.168.100.0/24", "10.255.0.0/16"]):
    print("prefix", p.prefix, p.status, list(p.tags.values_list("name", flat=True)))

vg = VLANGroup.objects.filter(name="fabric-dc2-vlans").first()
print("vlangroup", vg, list(vg.tags.values_list("name", flat=True)) if vg else None)
asn = ASNRange.objects.filter(name="fabric-dc2-asns").first()
print("asn", asn, list(asn.tags.values_list("name", flat=True)) if asn else None)
print("webhooks", [(w.id, w.name, w.payload_url[:70]) for w in Webhook.objects.all()])

"""Remove eda.nokia.com/source=netbox tag from fabric-dc2 devices.

ApplyTopology maps NetBox device tags to TopoNode labels; EDA CE forbids
setting eda.nokia.com/source on TopoNode CRs (system sets it on import).
"""
from dcim.models import Device, Site
from extras.models import Tag

site = Site.objects.get(name="fabric-dc2")
src_tag = Tag.objects.filter(name="eda.nokia.com/source=netbox").first()
if not src_tag:
    print("source tag not found in NetBox")
else:
    for d in Device.objects.filter(site=site):
        if src_tag in d.tags.all():
            d.tags.remove(src_tag)
            print(f"removed source tag from {d.name}")
        else:
            print(f"no source tag on {d.name}")

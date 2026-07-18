from dcim.models import Site, Device
from extras.models import Tag, CustomField

site = Site.objects.get(name="fabric-dc2")
print("site tags:", list(site.tags.values_list("name", flat=True)))
print("site status:", site.status)
print("site cf:", {k: getattr(site, k, None) for k in dir(site) if 'custom' in k.lower()})
try:
    print("eda_managed cf:", site.custom_field_data)
except Exception as e:
    print("custom_field_data error:", e)

for name in ["EDAManaged", "eda_managed"]:
    t = Tag.objects.filter(name=name).first()
    print(f"tag {name}:", t)

dev = Device.objects.filter(site=site).first()
if dev:
    print("device custom:", dev.custom_field_data)

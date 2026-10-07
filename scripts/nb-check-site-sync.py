from dcim.models import Site, Device
from extras.models import Tag, CustomField

site = Site.objects.get(name="fabric-dc2")
print("site tags:", list(site.tags.values_list("name", flat=True)))
print("site status:", site.status)
print("site cf:", {k: getattr(site, k, None) for k in dir(site) if 'custom' in k.lower()})
try:
    print("site custom_field_data:", site.custom_field_data)
except Exception as e:
    print("custom_field_data error:", e)

print("tag EDAManaged:", Tag.objects.filter(name="EDAManaged").first())
print("custom field eda_managed:", CustomField.objects.filter(name="eda_managed").first())

dev = Device.objects.filter(site=site).first()
if dev:
    print("device custom:", dev.custom_field_data)

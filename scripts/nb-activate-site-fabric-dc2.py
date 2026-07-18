from dcim.models import Site
site = Site.objects.get(name="fabric-dc2")
site.status = "active"
site.save()
print(f"site {site.name} status set to {site.status}")

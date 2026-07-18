from dcim.models import Site
site = Site.objects.get(name="fabric-dc2")
site.description = "Mode B fabric-dc2 lab site"
site.save()
print("site updated:", site.name, "region=", site.region, "tenant=", site.tenant, "status=", site.status)

from dcim.models import Site
site = Site.objects.get(name="fabric-dc2")
print("region:", site.region, "tenant:", site.tenant, "status:", site.status)

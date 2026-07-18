from dcim.choices import CableTypeChoices
if hasattr(CableTypeChoices, "values"): choices = list(CableTypeChoices.values())
else: choices = [x[0] if isinstance(x, tuple) else str(x) for x in CableTypeChoices]
from dcim.models import Cable, Site, Interface, CableTermination
from django.contrib.contenttypes.models import ContentType
s = Site.objects.get(name="fabric-dc2")
ct = ContentType.objects.get_for_model(Interface)
iface_ids = list(Interface.objects.filter(device__site=s).values_list("id", flat=True))
cable_ids = CableTermination.objects.filter(termination_type=ct, termination_id__in=iface_ids).values_list("cable_id", flat=True).distinct()
cables = Cable.objects.filter(id__in=cable_ids)
f = open("/tmp/cable_result.txt","w")
f.write("choices_cat6=" + str("cat6" in choices) + chr(10))
f.write("count=" + str(cables.count()) + chr(10))
updated = 0
for c in cables:
    f.write("%s %s %s" % (c.id, c.label, c.type) + chr(10))
    if str(c.type) == "mmr":
        c.type = "cat6"
        c.full_clean()
        c.save()
        updated += 1
f.write("updated=" + str(updated) + chr(10))
f.close()

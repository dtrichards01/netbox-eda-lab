from ipam.models import VLANGroup
print([f.name for f in VLANGroup._meta.get_fields() if hasattr(f,'name')][:20])
vg = VLANGroup.objects.first()
if vg:
    print("sample", vg.name, getattr(vg,'vid_ranges',None), getattr(vg,'min_vid',None), getattr(vg,'max_vid',None))

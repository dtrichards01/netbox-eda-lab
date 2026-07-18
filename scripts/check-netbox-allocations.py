"""Inspect NetBox IPAM pools tagged for EDA allocations."""
from extras.models import Tag
from ipam.models import Prefix, VLANGroup, ASNRange

for prefix in "eda-fabric-dc2", "eda-clab3", "eda-clab":
    tags = sorted(t.name for t in Tag.objects.filter(name__startswith=prefix))
    if tags:
        print(f"\n=== tags {prefix}* ===")
        print(tags)

print("\n=== fabric-dc2 pools ===")
for p in Prefix.objects.filter(tags__name__startswith="eda-fabric-dc2"):
    print(f"  prefix {p.prefix} status={p.status} tags={[t.name for t in p.tags.all()]}")
for v in VLANGroup.objects.filter(tags__name__startswith="eda-fabric-dc2"):
    print(f"  vlan-group {v.name} tags={[t.name for t in v.tags.all()]}")
for a in ASNRange.objects.filter(tags__name__startswith="eda-fabric-dc2"):
    print(f"  asn-range {a.name} {a.start}-{a.end} tags={[t.name for t in a.tags.all()]}")

print("\n=== clab3 pools ===")
for p in Prefix.objects.filter(tags__name__startswith="eda-clab3"):
    print(f"  prefix {p.prefix} status={p.status} tags={[t.name for t in p.tags.all()]}")
for v in VLANGroup.objects.filter(tags__name__startswith="eda-clab3"):
    print(f"  vlan-group {v.name} tags={[t.name for t in v.tags.all()]}")
for a in ASNRange.objects.filter(tags__name__startswith="eda-clab3"):
    print(f"  asn-range {a.name} {a.start}-{a.end} tags={[t.name for t in a.tags.all()]}")

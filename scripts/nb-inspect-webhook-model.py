from extras.models import Webhook, EventRule
import inspect
w = Webhook.objects.first()
if w:
    print("fields:", [f.name for f in Webhook._meta.get_fields() if hasattr(f, 'name') and not f.many_to_many and not f.one_to_many][:30])
    print("sample:", w.name, getattr(w,'payload_url',None), getattr(w,'url',None))
else:
    print("no webhooks")
print("EventRule fields:", [f.name for f in EventRule._meta.get_fields() if hasattr(f,'name')][:25])

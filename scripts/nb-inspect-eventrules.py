from extras.models import Webhook, EventRule
for w in Webhook.objects.all():
    print("WH", w.id, w.name, w.payload_url[:80])
for er in EventRule.objects.all():
    print("ER", er.id, er.name, er.enabled, er.action_type, er.event_types)
    print("  object_types:", list(er.object_types.values_list("app_label", "model")))

#!/usr/bin/env python3
"""Re-inject auth-config-fix sidecar after EDA operator stripped it on node reboot."""
import json, subprocess, time, pathlib

K = ["kubectl"]

def k(*a, input=None):
    return subprocess.run(K + list(a), capture_output=True, text=True, input=input)

proxy = pathlib.Path("/tmp/eda-auth-config-fix-proxy.py").read_text()
cm = {
    "apiVersion": "v1",
    "kind": "ConfigMap",
    "metadata": {
        "name": "eda-auth-config-fix",
        "namespace": "eda-system",
        "labels": {"eda.nokia.com/lab": "extk8s-identity-bridge"},
    },
    "data": {"proxy.py": proxy},
}
r = k("apply", "-f", "-", input=json.dumps(cm))
print("cm", r.returncode, r.stdout, (r.stderr or "")[-200:])

tb = json.loads(k("-n", "eda-system", "get", "deploy", "eda-toolbox", "-o", "json").stdout)
img = tb["spec"]["template"]["spec"]["containers"][0]["image"]
print("toolbox", img)

dep = json.loads(k("-n", "eda-system", "get", "deploy", "eda-api", "-o", "json").stdout)
names = [c["name"] for c in dep["spec"]["template"]["spec"]["containers"]]
vols = [v["name"] for v in dep["spec"]["template"]["spec"].get("volumes") or []]
print("containers", names, "volumes", vols)

cmd = [
    "bash", "-lc",
    "export http_proxy=http://10.158.100.2:8080 https_proxy=http://10.158.100.2:8080 "
    "HTTP_PROXY=http://10.158.100.2:8080 HTTPS_PROXY=http://10.158.100.2:8080 "
    "DEBIAN_FRONTEND=noninteractive; "
    "apt-get update -qq && apt-get install -y -qq python3 && exec python3 /cfg/proxy.py",
]
sidecar = {
    "name": "auth-config-fix",
    "image": img,
    "imagePullPolicy": "IfNotPresent",
    "command": cmd,
    "resources": {"requests": {"cpu": "25m", "memory": "64Mi"}},
    "volumeMounts": [
        {"name": "auth-config-fix", "mountPath": "/cfg"},
        {"name": "eda-api-issuer", "mountPath": "/var/run/eda/tls/api/client", "readOnly": True},
    ],
}
patch = []
if "auth-config-fix" not in vols:
    patch.append({"op": "add", "path": "/spec/template/spec/volumes/-", "value": {
        "name": "auth-config-fix",
        "configMap": {"name": "eda-auth-config-fix", "defaultMode": 365},
    }})
if "auth-config-fix" not in names:
    patch.append({"op": "add", "path": "/spec/template/spec/containers/-", "value": sidecar})
if patch:
    r = k("-n", "eda-system", "patch", "deploy", "eda-api", "--type", "json", "-p", json.dumps(patch))
    print("deploy", r.returncode, r.stdout, (r.stderr or "")[-400:])
else:
    print("sidecar already on deploy")

sis = json.loads(k("-n", "eda-system", "get", "sharedipservice", "eda-api", "-o", "json").stdout)
for p in sis["spec"]["ports"]:
    if p.get("name") == "apiserverhttps" or p.get("targetPort") in (9443, "9443"):
        p["targetPort"] = 8443
r = k("-n", "eda-system", "patch", "sharedipservice", "eda-api", "--type", "merge",
      "-p", json.dumps({"spec": {"ports": sis["spec"]["ports"]}}))
print("sis", r.returncode, r.stdout, (r.stderr or "")[-200:])
svc = json.loads(k("-n", "eda-system", "get", "svc", "eda-aggregated", "-o", "json").stdout)
for p in svc["spec"]["ports"]:
    if p.get("port") == 9500:
        p["targetPort"] = 8443
r = k("-n", "eda-system", "patch", "svc", "eda-aggregated", "--type", "merge",
      "-p", json.dumps({"spec": {"ports": svc["spec"]["ports"]}}))
print("svc", r.returncode, r.stdout, (r.stderr or "")[-200:])

for i in range(36):
    time.sleep(5)
    po = json.loads(k("-n", "eda-system", "get", "pods", "-l", "eda.nokia.com/app=apiserver", "-o", "json").stdout)
    items = po.get("items") or []
    if not items:
        print(i, "no pod"); continue
    it = items[0]
    st = [(c["name"], c.get("ready")) for c in it["status"].get("containerStatuses") or []]
    print(i, it["metadata"]["name"], it["status"].get("phase"), st)
    if st and all(c[1] for c in st) and any(c[0] == "auth-config-fix" for c in st):
        break

time.sleep(8)
p = subprocess.run(["curl", "-k", "-sS", "--max-time", "12", "https://100.124.186.63:9500/auth/config"],
                   capture_output=True, text=True)
print("auth", p.stdout)
p = subprocess.run(["curl", "-kI", "-sS", "--max-time", "12", "https://100.124.186.63:9500/ui/main/home"],
                   capture_output=True, text=True)
print("ui", "".join(p.stdout.splitlines(True)[:6]))

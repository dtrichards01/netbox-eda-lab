#!/usr/bin/env python3
"""Install notifier Zscaler mutating webhook and recreate the notifier pod."""
import json
import subprocess
import time
from pathlib import Path

CTX, NS = "kind-eda-demo-wsl2", "eda-system"
HERE = Path("/mnt/c/Users/darrenri/Documents/netbox-eda-lab/scripts/zscaler-notifier-trust")
TMP = Path("/tmp/zscaler-notifier-trust")
TMP.mkdir(parents=True, exist_ok=True)
for name in ("server.py", "start.sh", "manifest.yaml"):
    text = (HERE / name).read_text(encoding="utf-8").replace("\r\n", "\n").replace("\r", "\n")
    dest = TMP / name
    dest.write_text(text, encoding="utf-8", newline="\n")
    if name.endswith(".sh"):
        dest.chmod(0o755)
HERE = TMP


def k(*args):
    r = subprocess.run(
        ["kubectl", "--context", CTX, *args],
        capture_output=True,
        text=True,
    )
    return r


def must(r, what):
    if r.returncode:
        raise SystemExit(f"{what} failed:\n{r.stdout}\n{r.stderr}")
    return r


print("create webhook configmap")
r = k(
    "create",
    "configmap",
    "eda-zscaler-trust-webhook",
    "-n",
    NS,
    f"--from-file=server.py={HERE / 'server.py'}",
    f"--from-file=start.sh={HERE / 'start.sh'}",
    "--dry-run=client",
    "-o",
    "yaml",
)
must(r, "cm dry-run")
r2 = subprocess.run(
    ["kubectl", "--context", CTX, "apply", "-f", "-"],
    input=r.stdout,
    text=True,
    capture_output=True,
)
must(r2, "cm apply")
print(r2.stdout)
print("restart webhook to pick up server.py")
k("rollout", "restart", "deploy/eda-zscaler-trust-webhook", "-n", NS)

print("apply manifest")
r = k("apply", "-f", str(HERE / "manifest.yaml"))
must(r, "manifest")
print(r.stdout)

print("wait for TLS secret")
for i in range(30):
    r = k("get", "secret", "eda-zscaler-trust-webhook-tls", "-n", NS)
    if r.returncode == 0:
        print("secret ready")
        break
    print("  poll", i, r.stderr.strip()[:80])
    time.sleep(2)
else:
    raise SystemExit("TLS secret not ready")

print("wait webhook deploy (apt-get python3 may take a bit)")
r = k("rollout", "status", "deploy/eda-zscaler-trust-webhook", "-n", NS, "--timeout=180s")
print(r.stdout, r.stderr)
if r.returncode:
    print("---- webhook logs ----")
    print(k("logs", "-n", NS, "deploy/eda-zscaler-trust-webhook", "--tail=80").stdout)
    raise SystemExit("webhook not ready")

print("wait until listening :8443 and MutatingWebhook caBundle is set")
ok = False
for i in range(45):
    logs = k("logs", "-n", NS, "deploy/eda-zscaler-trust-webhook", "--tail=40").stdout
    ca = k(
        "get",
        "mutatingwebhookconfiguration",
        "eda-zscaler-trust-webhook",
        "-o",
        "jsonpath={.webhooks[0].clientConfig.caBundle}",
    ).stdout.strip()
    if "listening :8443" in logs and ca:
        ok = True
        break
    print("  poll", i, "listening" if "listening :8443" in logs else "not-listening", "ca" if ca else "no-ca")
    time.sleep(2)
if not ok:
    raise SystemExit("webhook not listening or caBundle empty")

print("delete notifier pod for injection")
r = k("delete", "pod", "-n", NS, "-l", "eda.nokia.com/app=eda-notifier", "--wait=true")
print(r.stdout, r.stderr)
r = k("rollout", "status", "deploy/eda-notifier", "-n", NS, "--timeout=180s")
print(r.stdout, r.stderr)

time.sleep(3)
r = k("exec", "-n", NS, "deploy/eda-notifier", "--", "printenv", "SSL_CERT_FILE")
print("SSL_CERT_FILE", r.stdout.strip() or "MISSING", r.stderr[:200])

r = k(
    "exec",
    "-n",
    NS,
    "deploy/eda-notifier",
    "--",
    "sh",
    "-c",
    "SSL_CERT_FILE=/etc/ssl/certs/external-proxy-trust.pem wget -q -O /dev/null https://discord.com/; echo $?",
)
print("wget discord rc", r.stdout.strip(), r.stderr[:300])

d = json.loads(k("get", "deploy", "eda-notifier", "-n", NS, "-o", "json").stdout)
env = [e.get("name") for e in d["spec"]["template"]["spec"]["containers"][0].get("env") or []]
print("deploy env (should still be stock)", env)

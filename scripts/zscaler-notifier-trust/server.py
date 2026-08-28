#!/usr/bin/env python3
"""Mutating admission webhook: inject Zscaler CA bundle into eda-notifier pods."""
import base64
import json
import ssl
import sys
from http.server import BaseHTTPRequestHandler, HTTPServer

MOUNT = "/etc/ssl/certs/external-proxy-trust.pem"
CM = "eda-external-proxy-trust-bundle"
KEY = "trust-bundle.pem"
VOL = "external-proxy-trust"
APP_LABELS = {"notifier", "eda-notifier"}


def patches_for(pod):
    spec = pod.get("spec") or {}
    containers = spec.get("containers") or []
    if not containers:
        return []
    env = containers[0].get("env") or []
    if any(e.get("name") == "SSL_CERT_FILE" for e in env):
        return []
    patches = []
    if "env" not in containers[0]:
        patches.append({"op": "add", "path": "/spec/containers/0/env", "value": []})
    patches.append(
        {
            "op": "add",
            "path": "/spec/containers/0/env/-",
            "value": {"name": "SSL_CERT_FILE", "value": MOUNT},
        }
    )
    patches.append(
        {
            "op": "add",
            "path": "/spec/containers/0/env/-",
            "value": {"name": "GIT_SSL_CAINFO", "value": MOUNT},
        }
    )
    if "volumeMounts" not in containers[0]:
        patches.append(
            {"op": "add", "path": "/spec/containers/0/volumeMounts", "value": []}
        )
    patches.append(
        {
            "op": "add",
            "path": "/spec/containers/0/volumeMounts/-",
            "value": {
                "name": VOL,
                "mountPath": MOUNT,
                "subPath": KEY,
                "readOnly": True,
            },
        }
    )
    vols = spec.get("volumes") or []
    if "volumes" not in spec:
        patches.append({"op": "add", "path": "/spec/volumes", "value": []})
    if not any(v.get("name") == VOL for v in vols):
        patches.append(
            {
                "op": "add",
                "path": "/spec/volumes/-",
                "value": {
                    "name": VOL,
                    "configMap": {
                        "name": CM,
                        "items": [{"key": KEY, "path": KEY}],
                    },
                },
            }
        )
    return patches


class Handler(BaseHTTPRequestHandler):
    def do_GET(self):
        body = b"ok\n"
        self.send_response(200)
        self.send_header("Content-Type", "text/plain")
        self.send_header("Content-Length", str(len(body)))
        self.end_headers()
        self.wfile.write(body)

    def do_POST(self):
        n = int(self.headers.get("Content-Length") or "0")
        raw = self.rfile.read(n) if n else b"{}"
        try:
            body = json.loads(raw.decode("utf-8") or "{}")
        except json.JSONDecodeError:
            body = {}
        req = body.get("request") or {}
        obj = req.get("object") or {}
        labels = (obj.get("metadata") or {}).get("labels") or {}
        uid = req.get("uid")
        patch = []
        if labels.get("eda.nokia.com/app") in APP_LABELS:
            patch = patches_for(obj)
            if patch:
                print("mutating notifier pod", (obj.get("metadata") or {}).get("name"), flush=True)
        resp = {
            "apiVersion": "admission.k8s.io/v1",
            "kind": "AdmissionReview",
            "response": {"uid": uid, "allowed": True},
        }
        if patch:
            resp["response"]["patchType"] = "JSONPatch"
            resp["response"]["patch"] = base64.b64encode(
                json.dumps(patch).encode()
            ).decode()
        data = json.dumps(resp).encode()
        self.send_response(200)
        self.send_header("Content-Type", "application/json")
        self.send_header("Content-Length", str(len(data)))
        self.end_headers()
        self.wfile.write(data)

    def log_message(self, fmt, *args):
        sys.stderr.write("%s\n" % (fmt % args))


def main():
    ctx = ssl.SSLContext(ssl.PROTOCOL_TLS_SERVER)
    ctx.load_cert_chain("/tls/tls.crt", "/tls/tls.key")
    httpd = HTTPServer(("0.0.0.0", 8443), Handler)
    httpd.socket = ctx.wrap_socket(httpd.socket, server_side=True)
    print("listening :8443", flush=True)
    httpd.serve_forever()


if __name__ == "__main__":
    main()

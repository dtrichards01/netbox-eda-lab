#!/usr/bin/env python3
"""Branch aggregated :9500 sidecar: same-origin Keycloak HTML/JSON, keep JWT issuer on .55."""
import http.client
import http.server
import json
import os
import re
import select
import socket
import socketserver
import ssl

for _k in ("http_proxy", "https_proxy", "HTTP_PROXY", "HTTPS_PROXY"):
    os.environ.pop(_k, None)
os.environ["NO_PROXY"] = "127.0.0.1,localhost,::1"

LISTEN = 8443
UPSTREAM_HOST = "127.0.0.1"
UPSTREAM_PORT = 9443
FROM = "https://100.124.186.55/core/proxy/v1/identity"
TO = "https://100.124.186.63:9500/core/proxy/v1/identity"
LOCAL = "https://127.0.0.1:9443"
PUBLIC = "https://100.124.186.63:9500"
# Keycloak derives issuer and endpoint URLs from Host; without this they become 127.0.0.1:9443.
ISSUER_HOST = "100.124.186.55"
AUTH = {
    "realm": "eda",
    "auth-server-url": TO + "/",
    "ssl-required": "",
    "resource": "auth",
    "public-client": True,
    "confidential-port": 0,
}
CERT = "/var/run/eda/tls/api/client/tls.crt"
KEY = "/var/run/eda/tls/api/client/tls.key"
SKIP_HDR = ("transfer-encoding", "connection", "content-length")
CTX = ssl._create_unverified_context()


def rewrite_json(data: bytes) -> bytes:
    try:
        obj = json.loads(data)
    except Exception:
        return data.replace(FROM.encode(), TO.encode()).replace(LOCAL.encode(), PUBLIC.encode())
    issuer = obj.get("issuer") if isinstance(obj, dict) else None
    dumped = json.dumps(obj).replace(FROM, TO).replace(LOCAL, PUBLIC)
    obj2 = json.loads(dumped)
    if isinstance(obj2, dict) and issuer:
        obj2["issuer"] = issuer
        aliases = obj2.get("mtls_endpoint_aliases")
        if isinstance(aliases, dict) and "issuer" in aliases:
            aliases["issuer"] = issuer
    return json.dumps(obj2).encode()


def rewrite_location(loc: str) -> str:
    loc = loc.replace(LOCAL, PUBLIC).replace(
        "https://eda-keycloak.eda-system.svc.cluster.local.:9443/core/proxy/v1/identity",
        TO,
    ).replace(
        "https://eda-keycloak.eda-system.svc.cluster.local:9443/core/proxy/v1/identity",
        TO,
    )
    if "iss=" in loc:
        pre, post = loc.split("iss=", 1)
        iss, rest = (post.split("&", 1) + [""])[:2]
        pre = pre.replace(FROM, TO).replace(
            "https://100.124.186.55/", "https://100.124.186.63:9500/"
        )
        if rest:
            return pre + "iss=" + iss + "&" + rest
        return pre + "iss=" + iss
    return loc.replace(FROM, TO)


def spa_path(path: str) -> str:
    p = path.split("?", 1)[0]
    if p == "/ui" or p.startswith("/ui/"):
        return "/"
    return path


class H(http.server.BaseHTTPRequestHandler):
    protocol_version = "HTTP/1.1"

    def do_GET(self):
        if self.path.split("?", 1)[0] == "/auth/config":
            b = json.dumps(AUTH).encode()
            self.send_response(200)
            self.send_header("Content-Type", "application/json; charset=utf-8")
            self.send_header("Content-Length", str(len(b)))
            self.send_header("Connection", "close")
            self.end_headers()
            self.wfile.write(b)
            return
        if (self.headers.get("Upgrade") or "").lower() == "websocket":
            self.tunnel_ws()
            return
        self.proxy()

    def tunnel_ws(self):
        """Pass WebSocket /events (and any Upgrade) through; http.client cannot."""
        raw = socket.create_connection((UPSTREAM_HOST, UPSTREAM_PORT), 30)
        up = CTX.wrap_socket(raw, server_hostname="127.0.0.1")
        lines = [f"{self.command} {self.path} HTTP/1.1"]
        have_host = False
        for hk, hv in self.headers.items():
            if hk.lower() == "host":
                lines.append(f"Host: 127.0.0.1:{UPSTREAM_PORT}")
                have_host = True
            else:
                lines.append(f"{hk}: {hv}")
        if not have_host:
            lines.append(f"Host: 127.0.0.1:{UPSTREAM_PORT}")
        up.sendall(("\r\n".join(lines) + "\r\n\r\n").encode())
        client = self.connection
        try:
            while True:
                r, _, err = select.select([client, up], [], [client, up], 120)
                if err:
                    break
                if not r:
                    continue
                if client in r:
                    data = client.recv(65536)
                    if not data:
                        break
                    up.sendall(data)
                if up in r:
                    data = up.recv(65536)
                    if not data:
                        break
                    client.sendall(data)
        except Exception as e:
            print("ws tunnel", e, flush=True)
        finally:
            try:
                up.close()
            except Exception:
                pass
        print("%s %s ws-closed" % (self.command, self.path.split("?", 1)[0]), flush=True)

    def do_HEAD(self):
        self.proxy()

    def do_POST(self):
        self.proxy()

    def do_PUT(self):
        self.proxy()

    def do_PATCH(self):
        self.proxy()

    def do_DELETE(self):
        self.proxy()

    def do_OPTIONS(self):
        self.proxy()

    def proxy(self):
        length = int(self.headers.get("Content-Length") or 0)
        body = self.rfile.read(length) if length else None
        up_path = spa_path(self.path)
        hdrs = {}
        for hk, hv in self.headers.items():
            if hk.lower() not in ("host", "connection", "content-length"):
                hdrs[hk] = hv
        if body:
            hdrs["Content-Length"] = str(len(body))
        if up_path.startswith("/core/proxy/v1/identity"):
            hdrs["Host"] = ISSUER_HOST
        try:
            # Rebase/restore/transaction POSTs block until git push completes (>30s under load).
            conn = http.client.HTTPSConnection(
                UPSTREAM_HOST, UPSTREAM_PORT, context=CTX, timeout=600
            )
            conn.request(self.command, up_path, body=body, headers=hdrs)
            resp = conn.getresponse()
            data = resp.read()
            ctype = (resp.getheader("Content-Type") or "").lower()
            path = up_path.split("?", 1)[0]
            if "json" in ctype or path.endswith("openid-configuration"):
                data = rewrite_json(data)
            elif "html" in ctype or "javascript" in ctype or "text/" in ctype:
                data = data.replace(FROM.encode(), TO.encode()).replace(LOCAL.encode(), PUBLIC.encode())
            self.send_response(resp.status)
            for hk, hv in resp.getheaders():
                lk = hk.lower()
                if lk in SKIP_HDR:
                    continue
                if lk == "location":
                    hv = rewrite_location(hv)
                if lk in ("x-frame-options", "content-security-policy"):
                    continue
                self.send_header(hk, hv)
            self.send_header("Content-Length", str(len(data)))
            self.send_header("Connection", "close")
            self.end_headers()
            self.wfile.write(data)
            conn.close()
        except Exception as e:
            msg = str(e).encode()
            self.send_response(502)
            self.send_header("Content-Type", "text/plain")
            self.send_header("Content-Length", str(len(msg)))
            self.send_header("Connection", "close")
            self.end_headers()
            self.wfile.write(msg)

    def log_message(self, fmt, *args):
        print(re.sub(r"token=[^ ]+", "token=<redacted>", fmt % args), flush=True)


class ThreadingHTTPSServer(socketserver.ThreadingMixIn, http.server.HTTPServer):
    daemon_threads = True
    allow_reuse_address = True
    request_queue_size = 128


httpd = ThreadingHTTPSServer(("0.0.0.0", LISTEN), H)
tls = ssl.SSLContext(ssl.PROTOCOL_TLS_SERVER)
tls.load_cert_chain(CERT, KEY)
httpd.socket = tls.wrap_socket(httpd.socket, server_side=True)
print("auth-config proxy listening", LISTEN, flush=True)
httpd.serve_forever()

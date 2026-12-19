"""Sample service: GET / counts a visit in Valkey, /healthz, /metrics. Standard library only."""
import json
import os
import socket
import sys
import time
from http.server import BaseHTTPRequestHandler, ThreadingHTTPServer

VALKEY = (os.environ.get("VALKEY_HOST", "valkey"), int(os.environ.get("VALKEY_PORT", "6379")))
PASSWORD = os.environ.get("VALKEY_PASSWORD", "")
POD = os.environ.get("HOSTNAME", "local")
STATS = {"requests": 0, "errors": 0}


def resp(*args):
    out = f"*{len(args)}\r\n"
    for a in args:
        a = str(a)
        out += f"${len(a.encode())}\r\n{a}\r\n"
    return out.encode()


def valkey(*cmd):
    with socket.create_connection(VALKEY, timeout=2) as s:
        f = s.makefile("rb")
        if PASSWORD:
            s.sendall(resp("AUTH", PASSWORD))
            if not f.readline().startswith(b"+"):
                raise RuntimeError("valkey auth failed")
        s.sendall(resp(*cmd))
        line = f.readline().decode().strip()
    if line.startswith("-"):
        raise RuntimeError(line)
    return line[1:]


def log(level, msg, **kw):
    print(json.dumps({"ts": time.strftime("%Y-%m-%dT%H:%M:%SZ", time.gmtime()), "level": level, "msg": msg, "pod": POD, **kw}), flush=True)


class Handler(BaseHTTPRequestHandler):
    def send(self, code, body, ctype="application/json"):
        data = body.encode()
        self.send_response(code)
        self.send_header("Content-Type", ctype)
        self.send_header("Content-Length", str(len(data)))
        self.end_headers()
        self.wfile.write(data)

    def do_GET(self):
        if self.path == "/healthz":
            return self.send(200, '{"status":"ok"}')
        if self.path == "/metrics":
            body = (
                "# TYPE sample_requests_total counter\n"
                f"sample_requests_total{{pod=\"{POD}\"}} {STATS['requests']}\n"
                "# TYPE sample_errors_total counter\n"
                f"sample_errors_total{{pod=\"{POD}\"}} {STATS['errors']}\n"
            )
            return self.send(200, body, "text/plain; version=0.0.4")
        STATS["requests"] += 1
        try:
            hits = int(valkey("INCR", "sample:hits"))
            log("info", "visit", path=self.path, hits=hits)
            self.send(200, json.dumps({"service": "sample-service", "pod": POD, "hits": hits}))
        except Exception as e:  # noqa: BLE001 - report any backend failure as 503
            STATS["errors"] += 1
            log("error", "valkey unavailable", error=str(e))
            self.send(503, json.dumps({"error": "valkey unavailable"}))

    def log_message(self, *args):
        pass


if __name__ == "__main__":
    log("info", "listening", port=8080)
    ThreadingHTTPServer(("", 8080), Handler).serve_forever()
    sys.exit(0)

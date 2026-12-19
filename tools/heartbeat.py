"""Heartbeat writer: insert one row per second into PostgreSQL and record every attempt.

Each attempt is one JSON line on stdout (and in --log): {"t": epoch, "ok": bool, "id": .., "ts": ..}.
The DR drill reads this log to find the last acknowledged write before the primary was lost
and the first successful write after it came back. Optionally pushes a gauge to VictoriaMetrics.
"""
from __future__ import annotations

import argparse
import json
import os
import time
import urllib.request

import psycopg


def push_metric(vm_url: str | None, ok: bool, last_id: int | None) -> None:
    if not vm_url:
        return
    lines = f"hcol_heartbeat_ok {int(ok)}\n"
    if last_id is not None:
        lines += f"hcol_heartbeat_last_id {last_id}\n"
    try:
        urllib.request.urlopen(f"{vm_url}/api/v1/import/prometheus", data=lines.encode(), timeout=2)
    except OSError:
        pass


def run(dsn: str, interval: float, log_path: str | None, vm_url: str | None, count: int | None) -> None:
    conn = None
    out = open(log_path, "a", buffering=1) if log_path else None  # noqa: SIM115 - kept open for the whole run
    n = 0
    while count is None or n < count:
        n += 1
        start = time.time()
        rec: dict = {"t": round(start, 3), "ok": False}
        try:
            if conn is None or conn.closed:
                conn = psycopg.connect(dsn, connect_timeout=2, autocommit=True)
            row = conn.execute("INSERT INTO heartbeat DEFAULT VALUES RETURNING id, extract(epoch from ts)").fetchone()
            rec.update(ok=True, id=row[0], ts=round(float(row[1]), 3))
        except psycopg.Error as e:
            rec["error"] = str(e).splitlines()[0][:160]
            if conn is not None:
                conn.close()
            conn = None
        line = json.dumps(rec)
        print(line, flush=True)
        if out:
            out.write(line + "\n")
        push_metric(vm_url, rec["ok"], rec.get("id"))
        time.sleep(max(0.0, interval - (time.time() - start)))


def main() -> None:
    p = argparse.ArgumentParser(description=__doc__)
    p.add_argument("--dsn", default=os.environ.get("HEARTBEAT_DSN", "host=pg-primary dbname=ops user=hcol"))
    p.add_argument("--interval", type=float, default=1.0)
    p.add_argument("--log")
    p.add_argument("--vm-url", default=os.environ.get("VM_URL"))
    p.add_argument("--count", type=int)
    a = p.parse_args()
    run(a.dsn, a.interval, a.log, a.vm_url, a.count)


if __name__ == "__main__":
    main()

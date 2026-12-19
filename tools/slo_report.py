"""Compare measured RPO/RTO from a DR drill with the SLO files and write a Markdown report.

Input: the drill result JSON written by scripts/dr-drill.sh:
  {"service": "postgresql", "destroyed_at": .., "last_ack_before": {"id", "ts"}, "restored_max": {"id", "ts"},
   "first_write_after": {"t", "id"}, "environment": "local"}
"""
from __future__ import annotations

import argparse
import json
from datetime import UTC, datetime
from pathlib import Path

import yaml


def load_slos(slo_dir: Path) -> dict[str, dict]:
    return {d["service"]: d for d in (yaml.safe_load(p.read_text()) for p in sorted(slo_dir.glob("*.yaml")))}


def measure(drill: dict) -> dict:
    """RPO: seconds of acknowledged writes lost. RTO: seconds from losing the host to the first write after it."""
    last = drill["last_ack_before"]
    restored = drill["restored_max"]
    lost_rows = max(0, last["id"] - restored["id"])
    rpo = max(0.0, last["ts"] - restored["ts"]) if lost_rows else 0.0
    rto = drill["first_write_after"]["t"] - drill["destroyed_at"]
    return {"rpo_seconds": round(rpo, 1), "rto_seconds": round(rto, 1), "lost_rows": lost_rows}


def verdict(measured: dict, slo: dict) -> dict:
    return {
        "rpo_ok": measured["rpo_seconds"] <= slo["rpo_seconds"],
        "rto_ok": measured["rto_seconds"] <= slo["rto_seconds"],
    }


def render(drill: dict, slos: dict[str, dict]) -> str:
    slo = slos[drill["service"]]
    m = measure(drill)
    v = verdict(m, slo)
    ts = lambda t: datetime.fromtimestamp(t, UTC).strftime("%Y-%m-%d %H:%M:%S UTC")
    ok = lambda b: "PASS" if b else "FAIL"
    rows = [
        "| Data store | Availability target | RPO target | RTO target |",
        "|---|---|---|---|",
        *[f"| {s['service']} | {s['availability']} % | {s['rpo_seconds']} s | {s['rto_seconds']} s |" for s in slos.values()],
    ]
    return "\n".join([
        f"# SLO report: {drill['service']} DR drill ({drill.get('environment', 'local')})",
        "",
        f"- Primary host destroyed: {ts(drill['destroyed_at'])}",
        f"- Last acknowledged heartbeat before: id {drill['last_ack_before']['id']} at {ts(drill['last_ack_before']['ts'])}",
        f"- Newest heartbeat in the restored database: id {drill['restored_max']['id']} at {ts(drill['restored_max']['ts'])}",
        f"- First successful write after restore: id {drill['first_write_after']['id']} at {ts(drill['first_write_after']['t'])}",
        f"- Acknowledged rows lost: {m['lost_rows']}",
        "",
        "| Measure | Measured | Objective | Result |",
        "|---|---|---|---|",
        f"| RPO | {m['rpo_seconds']} s | {slo['rpo_seconds']} s | {ok(v['rpo_ok'])} |",
        f"| RTO | {m['rto_seconds']} s | {slo['rto_seconds']} s | {ok(v['rto_ok'])} |",
        "",
        "## Objectives in slo/",
        "",
        *rows,
        "",
    ])


def main() -> None:
    p = argparse.ArgumentParser(description=__doc__)
    p.add_argument("drill_json")
    p.add_argument("--slo-dir", default="slo")
    p.add_argument("--out")
    a = p.parse_args()
    drill = json.loads(Path(a.drill_json).read_text())
    report = render(drill, load_slos(Path(a.slo_dir)))
    if a.out:
        Path(a.out).write_text(report)
    print(report)
    m = measure(drill)
    v = verdict(m, load_slos(Path(a.slo_dir))[drill["service"]])
    raise SystemExit(0 if all(v.values()) else 1)


if __name__ == "__main__":
    main()

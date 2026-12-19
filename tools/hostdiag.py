#!/usr/bin/env python3
"""hostdiag: cgroup v2 limits, throttling counters and namespaces of a running service.

Usage: hostdiag.py <systemd-unit | pid> [--root /]
Reads only /proc and /sys/fs/cgroup, so it runs on any Linux host, LXD guest or container
with Python 3 and no extra packages.
"""
from __future__ import annotations

import argparse
import os
import subprocess
from pathlib import Path

NAMESPACES = ["cgroup", "ipc", "mnt", "net", "pid", "time", "user", "uts"]


def parse_cgroup_path(proc_cgroup: str) -> str:
    """Return the unified (v2) cgroup path from /proc/<pid>/cgroup."""
    for line in proc_cgroup.splitlines():
        hier, _, path = line.split(":", 2)
        if hier == "0":
            return path
    raise ValueError("no cgroup v2 entry (is this a cgroup v1 host?)")


def parse_cpu_max(text: str) -> dict:
    quota, period = text.split()
    if quota == "max":
        return {"quota_us": None, "period_us": int(period), "cpus": None}
    return {"quota_us": int(quota), "period_us": int(period), "cpus": round(int(quota) / int(period), 2)}


def parse_flat_keyed(text: str) -> dict[str, int]:
    out = {}
    for line in text.splitlines():
        k, _, v = line.partition(" ")
        if v.strip().lstrip("-").isdigit():
            out[k] = int(v)
    return out


def human_bytes(v: str) -> str:
    if v.strip() == "max":
        return "max"
    n = float(v)
    for unit in ["B", "KiB", "MiB", "GiB", "TiB"]:
        if n < 1024:
            return f"{n:.1f} {unit}"
        n /= 1024
    return f"{n:.1f} PiB"


def resolve_pid(target: str) -> int:
    if target.isdigit():
        return int(target)
    out = subprocess.run(["systemctl", "show", "-p", "MainPID", "--value", target], capture_output=True, text=True, check=True)
    pid = int(out.stdout.strip() or 0)
    if pid == 0:
        raise SystemExit(f"{target}: not running")
    return pid


def read(p: Path) -> str | None:
    try:
        return p.read_text().strip()
    except OSError:
        return None


def report(pid: int, root: Path = Path("/")) -> list[str]:
    proc = root / "proc" / str(pid)
    cg = parse_cgroup_path((proc / "cgroup").read_text())
    base = root / "sys/fs/cgroup" / cg.lstrip("/")
    lines = [f"pid {pid}  comm {read(proc / 'comm')}", f"cgroup v2 path: {cg}"]
    cpu_max = read(base / "cpu.max")
    if cpu_max:
        c = parse_cpu_max(cpu_max)
        lines.append(f"cpu.max: {cpu_max}  (limit {c['cpus'] if c['cpus'] is not None else 'none'} CPUs)")
    stat = parse_flat_keyed(read(base / "cpu.stat") or "")
    if stat:
        lines.append(
            "cpu.stat: usage {:.1f} s, periods {}, throttled {} times, throttled {:.2f} s".format(
                stat.get("usage_usec", 0) / 1e6, stat.get("nr_periods", 0), stat.get("nr_throttled", 0),
                stat.get("throttled_usec", 0) / 1e6))
    for f in ["memory.max", "memory.current", "memory.high"]:
        v = read(base / f)
        if v is not None:
            lines.append(f"{f}: {human_bytes(v)}")
    pids = read(base / "pids.current")
    if pids:
        lines.append(f"pids.current: {pids} (max {read(base / 'pids.max')})")
    lines.append("namespaces (inode; same inode as pid 1 means shared with the host/guest init):")
    for ns in NAMESPACES:
        try:
            mine = os.readlink(proc / "ns" / ns)
            init = os.readlink(root / "proc/1/ns" / ns)
        except OSError:
            continue
        lines.append(f"  {ns:<7} {mine:<22} {'shared with init' if mine == init else 'own namespace'}")
    return lines


def main() -> None:
    p = argparse.ArgumentParser(description=__doc__, formatter_class=argparse.RawDescriptionHelpFormatter)
    p.add_argument("target", help="systemd unit name or PID")
    p.add_argument("--root", default="/")
    a = p.parse_args()
    print("\n".join(report(resolve_pid(a.target), Path(a.root))))


if __name__ == "__main__":
    main()

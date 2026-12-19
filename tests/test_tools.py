"""Happy-path tests for the ops tools."""
import sys
from pathlib import Path

import pytest

sys.path.insert(0, str(Path(__file__).resolve().parents[1] / "tools"))

import hostdiag
import slo_report

ROOT = Path(__file__).resolve().parents[1]


def test_hostdiag_parses_cgroup_v2_limits_and_throttling():
    assert hostdiag.parse_cgroup_path("0::/system.slice/valkey.service\n") == "/system.slice/valkey.service"
    assert hostdiag.parse_cpu_max("20000 100000") == {"quota_us": 20000, "period_us": 100000, "cpus": 0.2}
    assert hostdiag.parse_cpu_max("max 100000")["cpus"] is None
    stat = hostdiag.parse_flat_keyed("usage_usec 500\nnr_periods 40\nnr_throttled 31\nthrottled_usec 2500000\n")
    assert stat["nr_throttled"] == 31
    assert hostdiag.human_bytes("67108864") == "64.0 MiB"


def test_hostdiag_report_on_a_fake_proc_tree(tmp_path, monkeypatch):
    proc = tmp_path / "proc/42"
    proc.mkdir(parents=True)
    (proc / "cgroup").write_text("0::/system.slice/burn.service\n")
    (proc / "comm").write_text("python3\n")
    links = {("42", "net"): "net:[1]", ("1", "net"): "net:[1]", ("42", "pid"): "pid:[2]", ("1", "pid"): "pid:[9]"}

    def fake_readlink(path):
        key = (Path(path).parent.parent.name, Path(path).name)
        if key not in links:
            raise OSError(path)
        return links[key]

    monkeypatch.setattr(hostdiag.os, "readlink", fake_readlink)
    cg = tmp_path / "sys/fs/cgroup/system.slice/burn.service"
    cg.mkdir(parents=True)
    (cg / "cpu.max").write_text("20000 100000\n")
    (cg / "cpu.stat").write_text("usage_usec 900000\nnr_periods 50\nnr_throttled 45\nthrottled_usec 3000000\n")
    (cg / "memory.max").write_text("67108864\n")
    out = "\n".join(hostdiag.report(42, tmp_path))
    assert "limit 0.2 CPUs" in out
    assert "throttled 45 times" in out
    assert "net     net:[1]                shared with init" in out
    assert "own namespace" in out


@pytest.fixture
def drill():
    return {"service": "postgresql", "environment": "local", "destroyed_at": 1000.0,
            "last_ack_before": {"id": 120, "ts": 999.5}, "restored_max": {"id": 112, "ts": 991.4},
            "first_write_after": {"t": 1180.0, "id": 121}}


def test_slo_report_measures_rpo_and_rto(drill):
    m = slo_report.measure(drill)
    assert m == {"rpo_seconds": 8.1, "rto_seconds": 180.0, "lost_rows": 8}
    slos = slo_report.load_slos(ROOT / "slo")
    assert slo_report.verdict(m, slos["postgresql"]) == {"rpo_ok": True, "rto_ok": True}
    text = slo_report.render(drill, slos)
    assert "| RPO | 8.1 s | 30 s | PASS |" in text
    assert "| valkey |" in text

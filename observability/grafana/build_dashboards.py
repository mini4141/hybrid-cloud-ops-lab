"""Generate the provisioned Grafana dashboards (run after editing; the JSON files are committed)."""
import json
from pathlib import Path

DS = {"type": "prometheus", "uid": "vm"}


def panel(i, title, exprs, x, y, w=8, h=7, kind="timeseries", unit=None, legend="{{instance}}"):
    p = {"id": i, "type": kind, "title": title, "datasource": DS, "gridPos": {"x": x, "y": y, "w": w, "h": h},
         "targets": [{"refId": chr(65 + n), "expr": e, "legendFormat": legend} for n, e in enumerate(exprs)],
         "fieldConfig": {"defaults": {"unit": unit} if unit else {}, "overrides": []}, "options": {}}
    if kind == "stat":
        p["options"] = {"colorMode": "background", "graphMode": "none", "reduceOptions": {"calcs": ["lastNotNull"]}}
        p["fieldConfig"]["defaults"]["thresholds"] = {"mode": "absolute", "steps": [{"color": "red", "value": None}, {"color": "green", "value": 1}]}
    return p


def dashboard(uid, title, panels, refresh="10s", time_from="now-30m"):
    return {"uid": uid, "title": title, "schemaVersion": 39, "refresh": refresh, "time": {"from": time_from, "to": "now"},
            "tags": ["hcol"], "panels": panels}


fleet = dashboard("hcol-fleet", "Fleet and data stores", [
    panel(1, "Targets up", ['up'], 0, 0, w=24, h=4, kind="stat", legend="{{job}} {{instance}}"),
    panel(2, "CPU busy %", ['100 - avg by (instance) (rate(node_cpu_seconds_total{mode="idle"}[1m])) * 100'], 0, 4, unit="percent"),
    panel(3, "Memory used", ['node_memory_MemTotal_bytes - node_memory_MemAvailable_bytes'], 8, 4, unit="bytes"),
    panel(4, "Network receive", ['sum by (instance) (rate(node_network_receive_bytes_total{device!="lo"}[1m]))'], 16, 4, unit="Bps"),
    panel(5, "PostgreSQL commits/s", ['sum by (datname) (rate(pg_stat_database_xact_commit{datname="ops"}[1m]))'], 0, 11, legend="{{datname}}"),
    panel(6, "PostgreSQL replication lag", ['pg_replication_lag_seconds'], 8, 11, unit="s"),
    panel(7, "Valkey commands/s and keys", ['rate(redis_commands_processed_total[1m])', 'sum(redis_db_keys)'], 16, 11, legend="{{__name__}}"),
    panel(8, "MinIO objects per bucket", ['minio_bucket_usage_object_total'], 0, 18, legend="{{bucket}}"),
    panel(9, "MinIO used bytes", ['sum(minio_bucket_usage_total_bytes)'], 8, 18, unit="bytes", legend="all buckets"),
    panel(10, "Sample service requests/s", ['sum by (pod) (rate(sample_requests_total[1m]))'], 16, 18, legend="{{pod}}"),
])
dr = dashboard("hcol-dr", "DR drill: PostgreSQL primary loss", [
    panel(1, "Heartbeat write succeeded (1) / failed (0)", ['hcol_heartbeat_ok'], 0, 0, w=24, h=7, legend="heartbeat"),
    panel(2, "Heartbeat rows written per second", ['rate(hcol_heartbeat_last_id[30s])'], 0, 7, w=12, legend="rows/s"),
    panel(3, "Drill phase (1 destroyed, 2 rebuilding, 0 done)", ['hcol_drill_phase'], 12, 7, w=12, legend="phase"),
    panel(4, "Primary exporter sees PostgreSQL up", ['pg_up'], 0, 14, w=12, legend="pg_up"),
    panel(5, "WAL archived (count)", ['pg_stat_archiver_archived_count'], 12, 14, w=12, legend="archived"),
], refresh="5s", time_from="now-15m")

out = Path(__file__).parent / "dashboards"
for d in (fleet, dr):
    (out / f"{d['uid']}.json").write_text(json.dumps(d, indent=1) + "\n")

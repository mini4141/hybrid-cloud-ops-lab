#!/usr/bin/env bash
# Headline DR drill on the AWS host: the LXD container running the PostgreSQL primary is deleted, a new one is
# launched, Ansible rebuilds it and pgBackRest restores from S3 (ap-southeast-2). RPO/RTO against slo/postgresql.yaml.
set -euo pipefail
cd /opt/hcol/repo
OUT=/opt/hcol/dr; mkdir -p "$OUT"
HB=/var/log/hcol-heartbeat.jsonl
APP_PW=$(jq -r .pg_app_password /opt/hcol/secrets.json)
sql() { lxc exec pg-primary -- runuser -u postgres -- psql -d ops -XAtc "$1"; }
vm_event() { curl -s --data-binary "hcol_drill_phase $1" http://obs.lxd:8428/api/v1/import/prometheus >/dev/null || true; }
now() { python3 -c "import time;print(round(time.time(),3))"; }

if ! systemctl is-active -q hcol-heartbeat; then
  systemctl reset-failed hcol-heartbeat 2>/dev/null || true
  systemd-run --unit hcol-heartbeat python3 -u /opt/hcol/repo/tools/heartbeat.py \
    --dsn "host=pg-primary.lxd dbname=ops user=hcol password=$APP_PW" --log "$HB" --vm-url http://obs.lxd:8428
  sleep 60
fi
sleep 30
{
echo "== backups before the drill"; lxc exec pg-primary -- runuser -u postgres -- pgbackrest --stanza=main info
echo "== rows before: $(sql 'select count(*), max(id) from heartbeat')"
echo "== LXD fleet"; lxc list -c nst4 --format compact
vm_event 1
T0=$(now)
echo "== $(date -u +%T) destroying LXD container pg-primary (lxc delete --force: instance and its disk)"
lxc delete --force pg-primary
echo "== $(date -u +%T) launching a new pg-primary"
lxc launch ubuntu:24.04 pg-primary -c limits.memory=2GiB -c limits.cpu=2 >/dev/null
for _ in $(seq 1 60); do lxc exec pg-primary -- true 2>/dev/null && break; sleep 2; done
lxc exec pg-primary -- cloud-init status --wait >/dev/null || true
vm_event 2
echo "== $(date -u +%T) Ansible: base, agents, PostgreSQL role (finds the backup in S3 and restores)"
bash scripts/host/lab.sh ansible --limit pg-primary 2>&1 | grep -E "TASK \[postgresql : (Restore|Start|Wait)|fatal|PLAY RECAP|pg-primary +:" | tail -12
echo "== $(date -u +%T) waiting for the heartbeat writer to succeed again"
for _ in $(seq 1 180); do
  python3 - "$HB" "$T0" <<'PY' && break
import json, sys
t0 = float(sys.argv[2])
sys.exit(0 if any(json.loads(l)["t"] > t0 for l in open(sys.argv[1]) if '"ok": true' in l) else 1)
PY
  sleep 1
done
vm_event 0
RESTORED=$(sql "select id, extract(epoch from ts) from heartbeat where ts < to_timestamp($T0) order by id desc limit 1")
echo "== restored database: newest row before the loss = $RESTORED"
python3 - "$HB" "$T0" "$RESTORED" > "$OUT/drill.json" <<'PY'
import json, sys
log, t0, restored = sys.argv[1], float(sys.argv[2]), sys.argv[3].split("|")
recs = [json.loads(l) for l in open(log)]
before = [r for r in recs if r["ok"] and r["t"] < t0]
after = [r for r in recs if r["ok"] and r["t"] > t0]
print(json.dumps({"service": "postgresql", "environment": "aws", "destroyed_at": t0,
  "last_ack_before": {"id": before[-1]["id"], "ts": before[-1]["ts"]},
  "restored_max": {"id": int(restored[0]), "ts": float(restored[1])},
  "first_write_after": {"t": after[0]["t"], "id": after[0]["id"]},
  "failed_attempts": sum(1 for r in recs if not r["ok"] and t0 < r["t"] < after[0]["t"])}, indent=1))
PY
cat "$OUT/drill.json"
echo "== $(date -u +%T) reseeding the replica onto the new timeline"
bash scripts/host/lab.sh ansible --limit pg-replica -e pg_reseed=true 2>&1 | grep -A2 "PLAY RECAP"
sleep 5
echo "== replication: $(sql "select application_name, state from pg_stat_replication")"
echo "== backups after the drill"; lxc exec pg-primary -- runuser -u postgres -- pgbackrest --stanza=main info
} 2>&1 | tee "$OUT/dr-drill.txt"
python3 tools/slo_report.py "$OUT/drill.json" --slo-dir slo --out "$OUT/slo-report.md" | tee -a "$OUT/dr-drill.txt"

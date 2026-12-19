#!/usr/bin/env bash
# Headline DR drill (local): heartbeat writes every second, the PostgreSQL primary's host is destroyed,
# rebuilt by Ansible and restored by pgBackRest from object storage. Reports RPO and RTO against slo/postgresql.yaml.
. "$(dirname "$0")/env.sh"
cd "$ROOT"
. "$LOCAL/secrets.env"
OUT="$LOCAL/reports/dr"; mkdir -p "$OUT"
HB="$LOCAL/heartbeat.jsonl"
sql() { dexec hcol-pg-primary runuser -u postgres -- psql -d ops -XAtc "$1"; }
now() { python -c "import time;print(round(time.time(),3))"; }
vm_event() { curl -s --data-binary "hcol_drill_phase $1" http://127.0.0.1:18428/api/v1/import/prometheus >/dev/null || true; }

docker ps --format '{{.Names}}' | grep -qx hcol-heartbeat || bash scripts/seed.sh >/dev/null
log "heartbeat running; letting it write for 30 s"
sleep 30
{
echo "== backups before the drill"; dexec hcol-pg-primary runuser -u postgres -- pgbackrest --stanza=main info
echo "== rows before: $(sql 'select count(*), max(id) from heartbeat')"
vm_event 1
T0=$(now)
echo "== $(date -u +%T) destroying host pg-primary (docker rm -f: container, disk and all)"
docker rm -f hcol-pg-primary >/dev/null
echo "== $(date -u +%T) rebuilding the host"
docker compose up -d pg-primary 2>&1 | tail -1
vm_event 2
echo "== $(date -u +%T) Ansible: base, agents, PostgreSQL role (detects the backup and restores)"
bash scripts/ansible.sh ansible-playbook -i inventories/local site.yml --limit pg-primary 2>&1 | grep -E "TASK \[postgresql|changed:|failed|fatal|PLAY RECAP|pg-primary +:" | grep -vE "^\s*$" | tail -40
echo "== $(date -u +%T) waiting for the heartbeat writer to succeed again"
for _ in $(seq 1 120); do
  python - "$HB" "$T0" <<'PY' && break
import json, sys
t0 = float(sys.argv[2])
ok = [json.loads(l) for l in open(sys.argv[1]) if '"ok": true' in l]
sys.exit(0 if any(r["t"] > t0 for r in ok) else 1)
PY
  sleep 1
done
vm_event 0
RESTORED=$(sql "select id, extract(epoch from ts) from heartbeat where ts < to_timestamp($T0) order by id desc limit 1")
echo "== restored database: newest row before the loss = $RESTORED"
python - "$HB" "$T0" "$RESTORED" "${DRILL_ENV:-local}" > "$OUT/drill.json" <<'PY'
import json, sys
log, t0, restored, env = sys.argv[1], float(sys.argv[2]), sys.argv[3].split("|"), sys.argv[4]
recs = [json.loads(l) for l in open(log)]
before = [r for r in recs if r["ok"] and r["t"] < t0]
after = [r for r in recs if r["ok"] and r["t"] > t0]
print(json.dumps({"service": "postgresql", "environment": env, "destroyed_at": t0,
  "last_ack_before": {"id": before[-1]["id"], "ts": before[-1]["ts"]},
  "restored_max": {"id": int(restored[0]), "ts": float(restored[1])},
  "first_write_after": {"t": after[0]["t"], "id": after[0]["id"]},
  "failed_attempts": sum(1 for r in recs if not r["ok"] and r["t"] > t0 and r["t"] < after[0]["t"])}, indent=1))
PY
cat "$OUT/drill.json"
echo "== $(date -u +%T) reseeding the replica onto the new timeline"
bash scripts/ansible.sh ansible-playbook -i inventories/local site.yml --limit pg-replica -e pg_reseed=true 2>&1 | grep -A3 "PLAY RECAP"
sleep 5
echo "== replication: $(sql "select application_name, state, sync_state from pg_stat_replication")"
echo "== backups after the drill"; dexec hcol-pg-primary runuser -u postgres -- pgbackrest --stanza=main info
} 2>&1 | tee "$OUT/dr-drill.txt"
MSYS_NO_PATHCONV=1 docker run --rm -v "$(winpath "$ROOT/slo"):/slo:ro" -v "$(winpath "$OUT"):/out" hcol-tools:1 \
  python slo_report.py /out/drill.json --slo-dir /slo --out /out/slo-report.md | tee -a "$OUT/dr-drill.txt"

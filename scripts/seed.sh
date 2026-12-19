#!/usr/bin/env bash
# Demo data: start the heartbeat writer, put traffic through the sample service, take a Valkey snapshot,
# run the MinIO mirror once, and create the Kibana data view and the saved search for errors.
. "$(dirname "$0")/env.sh"
cd "$ROOT"
. "$LOCAL/secrets.env"
if ! docker ps --format '{{.Names}}' | grep -qx hcol-heartbeat; then
  docker rm -f hcol-heartbeat >/dev/null 2>&1 || true
  log "heartbeat writer (1 row per second)"
  MSYS_NO_PATHCONV=1 docker run -d --name hcol-heartbeat --network "$NETWORK" --label hcol.project=$PROJECT \
    -e HEARTBEAT_DSN="host=pg-primary dbname=ops user=hcol password=$PG_APP_PASSWORD" -e VM_URL=http://victoriametrics:8428 \
    -v "$(winpath "$LOCAL"):/local" hcol-tools:1 python -u heartbeat.py --log /local/heartbeat.jsonl >/dev/null
fi
log "traffic through the sample service"
for _ in $(seq 1 30); do curl -s -o /dev/null http://127.0.0.1:18080/ || true; done
curl -s http://127.0.0.1:18080/; echo
log "Valkey snapshot to MinIO and the bucket mirror"
dexec hcol-valkey systemctl start valkey-backup.service
dexec hcol-minio systemctl start fleet-mirror.service
bash scripts/kibana-setup.sh http://127.0.0.1:15601

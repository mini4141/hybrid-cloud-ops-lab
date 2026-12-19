#!/usr/bin/env bash
# Host-side smoke checks (run through SSM by scripts/cloud-smoke.sh). One PASS/FAIL line per check.
set -u
set -a; . /opt/hcol/cloud.env; set +a
VPW=$(jq -r .valkey_password /opt/hcol/secrets.json)
ok() { if bash -c "$2" >/dev/null 2>&1; then echo "PASS $1"; else echo "FAIL $1"; fi; }
ok "all VictoriaMetrics targets up" \
  '[ "$(curl -s http://obs.lxd:8428/api/v1/query --data-urlencode query=up | jq "[.data.result[] | select(.value[1]==\"0\")] | length")" = 0 ]'
ok "Elasticsearch has fleet logs" '[ "$(curl -s "http://obs.lxd:9200/fleet-logs-*/_count" | jq .count)" -gt 0 ]'
ok "PostgreSQL replica streaming" 'lxc exec pg-primary -- runuser -u postgres -- psql -XAtc "select state from pg_stat_replication" | grep -q streaming'
ok "pgBackRest has backups in repo1 (S3 bucket) and repo2 (second S3 bucket, DR copy)" \
  'lxc exec pg-primary -- runuser -u postgres -- pgbackrest --stanza=main --output=json info | jq -e "[.[0].backup[].database[\"repo-key\"]] | unique | length == 2"'
ok "Valkey answers PING" "lxc exec valkey -- env REDISCLI_AUTH=$VPW valkey-cli PING | grep -q PONG"
ok "MicroShift node Ready" 'kubectl get nodes | grep -q " Ready"'
ok "OpenShift Route serves the sample service" 'curl -fsS -H "Host: sample-service.apps.hcol.lab" http://microshift.lxd:9080/ | grep -q hits'
ok "RDS PostgreSQL reachable from the VPC (TLS)" \
  'PGPASSWORD="$RDS_PASSWORD" psql "host=$RDS_HOST user=hcoladmin dbname=ops sslmode=require" -XAtc "select 1"'

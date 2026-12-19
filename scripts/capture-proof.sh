#!/usr/bin/env bash
# Capture proof for a phase: phase1 (local lab) or phase2 (AWS). Screenshots are taken headless with Playwright.
. "$(dirname "$0")/env.sh"
PHASE="${1:-phase1}"
cd "$ROOT"
R="$LOCAL/reports"
. "$LOCAL/secrets.env" 2>/dev/null || true
redact() { sed -E -e 's/[0-9]{12}/<account-id>/g' -e 's/AKIA[A-Z0-9]{16}/<access-key>/g' -e "s/${OPERATOR_IP:-__none__}/<operator-ip>/g" \
  -e 's/(password=)[^ "]+/\1<redacted>/g'; }
shoot() { (cd scripts/proof && [ -d node_modules ] || PLAYWRIGHT_SKIP_BROWSER_DOWNLOAD=1 npm install --no-audit --no-fund >/dev/null; cd "$ROOT/scripts/proof" && node shoot.mjs "$1"); }
spec() { python -c "import json,sys;print(json.dumps([dict(url=a,file=b,delay=int(c)) for a,b,c in (x.split('|') for x in sys.argv[1:])]))" "$@"; }

if [ "$PHASE" = phase1 ]; then
  P=proof/phase1-local; mkdir -p $P/tests $P/logs $P/screenshots
  cp "$R/pytest.xml" $P/tests/pytest.xml 2>/dev/null || true
  for t in summary terraform-validate terragrunt-plan ansible-syntax-lint ansible-check ansible-idempotence helmfile-lint helmfile-diff; do
    [ -f "$R/$t.txt" ] && redact < "$R/$t.txt" > "$P/tests/$t.txt"
  done
  redact < "$R/ansible-run.txt" > $P/logs/ansible-run.txt
  redact < "$R/terragrunt-plan-full.txt" > $P/logs/terragrunt-plan.txt
  { echo "== helmfile -e local diff (first deploy: everything is new)"; cat "$R/helmfile-diff-initial.txt"; echo; echo "== helmfile -e local diff after sync"; cat "$R/helmfile-diff.txt"; } | redact > $P/logs/helmfile-diff.txt
  sed -E 's/\x1b\[[0-9;]*m//g' "$R/gitlab-ci-local.txt" | redact > $P/logs/gitlab-ci-local.txt
  redact < "$R/dr/dr-drill.txt" > $P/logs/dr-drill.txt
  cp "$R/dr/slo-report.md" $P/logs/slo-report.md
  cp "$R/dr/drill.json" $P/logs/dr-drill.json
  cp "$R/hostdiag.txt" $P/logs/hostdiag.txt
  KC="$(winpath "$KUBECONFIG_LOCAL")"
  { echo "\$ kubectl get nodes -o wide"; KUBECONFIG="$KC" kubectl get nodes -o wide
    echo; echo "\$ kubectl -n hcol get pods,svc"; KUBECONFIG="$KC" kubectl -n hcol get pods,svc
    echo; echo "\$ curl http://127.0.0.1:18080/ (sample service, counter in Valkey)"; for _ in 1 2 3; do curl -s http://127.0.0.1:18080/; echo; done
    echo; echo "\$ helm list -n hcol"; MSYS_NO_PATHCONV=1 docker run --rm --network "$NETWORK" -v "$(winpath "$LOCAL/kubeconfig-internal"):/kube/config:ro" -e KUBECONFIG=/kube/config --entrypoint helm "$HELMFILE_IMAGE" list -n hcol
  } > $P/logs/kind-pods.txt 2>&1
  { echo "== PostgreSQL (pg-primary)"; dexec hcol-pg-primary runuser -u postgres -- psql -d ops -Xc "select version()" -c "select count(*) as heartbeat_rows, max(ts) as newest from heartbeat" -c "select application_name, state, sync_state from pg_stat_replication" -c "select timeline_id from pg_control_checkpoint()"
    echo "== pgBackRest"; dexec hcol-pg-primary runuser -u postgres -- pgbackrest --stanza=main info
    echo "== PostgreSQL (pg-replica)"; dexec hcol-pg-replica runuser -u postgres -- psql -d ops -XAtc "select 'in recovery: ' || pg_is_in_recovery() || ', rows: ' || count(*) from heartbeat"
    echo "== Valkey"; dexec hcol-valkey sh -c 'REDISCLI_AUTH="$(grep ^requirepass /etc/valkey/valkey.conf | cut -d" " -f2)" sh -c "valkey-cli INFO server | grep -E \"valkey_version|redis_mode\"; valkey-cli INFO keyspace; echo sample:hits = \$(valkey-cli GET sample:hits)"'
    echo "== MinIO buckets (rclone lsl fleet:)"; dexec hcol-minio sh -c 'RCLONE_NO_CHECK_CERTIFICATE=true RCLONE_CONFIG=/etc/rclone/rclone.conf rclone lsd fleet: && echo "-- valkey-backups" && RCLONE_NO_CHECK_CERTIFICATE=true RCLONE_CONFIG=/etc/rclone/rclone.conf rclone lsl fleet:valkey-backups | tail -3 && echo "-- mirror (fleet-mirror/valkey-backups)" && RCLONE_NO_CHECK_CERTIFICATE=true RCLONE_CONFIG=/etc/rclone/rclone.conf rclone lsl fleet:fleet-mirror | tail -3 && echo "-- pgbackrest repo1 / repo2 sizes" && RCLONE_NO_CHECK_CERTIFICATE=true RCLONE_CONFIG=/etc/rclone/rclone.conf rclone size fleet:pgbackrest && RCLONE_NO_CHECK_CERTIFICATE=true RCLONE_CONFIG=/etc/rclone/rclone.conf rclone size fleet:pgbackrest-dr'
    echo "== Services on each host"; for h in pg-primary pg-replica valkey minio; do echo "$h: $(dexec hcol-$h systemctl is-active node_exporter filebeat | tr '\n' ' ')"; done
  } 2>&1 | redact > $P/logs/data-stores.txt
  { echo "== VictoriaMetrics targets (up)"; curl -s http://127.0.0.1:18428/api/v1/query --data-urlencode query=up | python -c "import json,sys;[print(r['metric']['job'],r['metric'].get('instance'),r['value'][1]) for r in json.load(sys.stdin)['data']['result']]"
    echo; echo "== Elasticsearch fleet-logs by host and level"; curl -s 'http://127.0.0.1:19200/fleet-logs-*/_search?size=0' -H 'Content-Type: application/json' -d '{"aggs":{"host":{"terms":{"field":"fleet_host.keyword"}},"level":{"terms":{"field":"level.keyword"}}}}' | python -c "import json,sys;d=json.load(sys.stdin)['aggregations'];[print(k,[(b['key'],b['doc_count']) for b in v['buckets']]) for k,v in d.items()]"
  } > $P/logs/observability.txt
  read -r FROM TO < <(python -c "import json;d=json.load(open('$(winpath "$R/dr/drill.json")'));print(int(d['destroyed_at']*1000)-120000, int(d['first_write_after']['t']*1000)+240000)")
  spec "http://127.0.0.1:13000/d/hcol-fleet/x?orgId=1&from=now-30m&to=now&kiosk|$(winpath "$ROOT/$P/screenshots/01-grafana-fleet.png")|8000" \
       "http://127.0.0.1:15601/app/discover#/view/fleet-errors?_g=(time:(from:now-3h,to:now))|$(winpath "$ROOT/$P/screenshots/02-kibana.png")|12000" \
       "http://127.0.0.1:13000/d/hcol-dr/x?orgId=1&from=$FROM&to=$TO&kiosk|$(winpath "$ROOT/$P/screenshots/03-grafana-dr-drill.png")|8000" \
       "https://github.com/mini4141/hybrid-cloud-ops-lab/actions|$(winpath "$ROOT/$P/screenshots/04-ci.png")|5000" > "$LOCAL/shots-phase1.json"
  shoot "$(winpath "$LOCAL/shots-phase1.json")"
fi
echo "proof captured for $PHASE"

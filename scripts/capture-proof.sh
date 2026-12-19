#!/usr/bin/env bash
# Capture proof for a phase: phase1 (local lab) or phase2 (AWS). Screenshots are taken headless with Playwright.
. "$(dirname "$0")/env.sh"
PHASE="${1:-phase1}"
cd "$ROOT"
R="$LOCAL/reports"
. "$LOCAL/secrets.env" 2>/dev/null || true
redact() { sed -E -e "s/${AWS_ACCOUNT_ID:-__none__}/<account-id>/g" -e 's/arn:aws:([a-z0-9-]+):([a-z0-9-]*):[0-9]{12}:/arn:aws:\1:\2:<account-id>:/g' -e 's/AKIA[A-Z0-9]{16}/<access-key>/g' -e "s/${OPERATOR_IP:-__none__}/<operator-ip>/g" \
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
if [ "$PHASE" = phase2 ]; then
  . "$LOCAL/cloud.env"; . "$LOCAL/operator.env"
  AWS_ACCOUNT_ID=$(aws sts get-caller-identity --query Account --output text)
  P=proof/phase2-cloud; C="$R/cloud"; mkdir -p $P/tests $P/logs $P/screenshots
  rem() { bash scripts/remote.sh "$1" 900 | redact || true; }
  bash scripts/cloud-smoke.sh 2>&1 | redact > $P/tests/cloud-smoke.txt || true
  rem 'echo "\$ lxc list"; lxc list -c nst4 --format compact; echo; echo "\$ lxc info microshift | head"; lxc info microshift | head -12; echo; echo "\$ lxc storage list; lxc network list"; lxc storage list --format compact; lxc network list --format compact' > $P/logs/lxc-list.txt
  rem 'echo "\$ kubectl get nodes -o wide"; kubectl get nodes -o wide; echo; echo "\$ kubectl get clusterversion,infrastructure 2>/dev/null || oc version"; kubectl version 2>&1 | tail -2; lxc exec microshift -- docker exec $(lxc exec microshift -- docker ps -q | head -1) microshift version 2>/dev/null; echo; echo "\$ kubectl -n hcol get pods,svc,routes -o wide"; kubectl -n hcol get pods,svc,routes -o wide; echo; echo "\$ kubectl get pods -A"; kubectl get pods -A; echo; echo "\$ helm list -n hcol"; helm list -n hcol; echo; echo "\$ curl -H Host:sample-service.apps.hcol.lab http://microshift.lxd:9080/ (OpenShift router)"; for i in 1 2 3; do curl -s -H "Host: sample-service.apps.hcol.lab" http://microshift.lxd:9080/; echo; done' > $P/logs/microshift-pods.txt
  rem 'set -a; . /home/ubuntu/admin-openrc; set +a; echo "\$ openstack server list"; openstack server list; echo "\$ openstack volume list"; openstack volume list; echo "\$ openstack network list"; openstack network list; echo "\$ openstack subnet list"; openstack subnet list; echo "\$ openstack router list"; openstack router list; echo "\$ openstack image list"; openstack image list; echo "\$ openstack flavor list"; openstack flavor list; srv=$(openstack server list -f value -c ID | head -1); [ -n "$srv" ] && { echo "\$ openstack server show"; openstack server show "$srv" -c name -c status -c addresses -c volumes_attached -c OS-EXT-SRV-ATTR:hypervisor_hostname; echo "\$ openstack console log show (tail)"; openstack console log show "$srv" | tail -15; }' 2>&1 | sed -E 's/(OS_PASSWORD=)[^ ]+/\1<redacted>/' > $P/logs/openstack-resources.txt
  rem 'cat /opt/hcol/dr/dr-drill.txt' > $P/logs/cloud-dr-drill.txt
  rem 'cat /opt/hcol/dr/slo-report.md' > $P/logs/cloud-slo-report.md
  rem 'cat /opt/hcol/dr/drill.json' > $P/logs/cloud-dr-drill.json
  rem 'bash scripts/hostdiag-demo.sh cloud 2>/dev/null || lxc exec valkey -- sh -c "systemctl stop hcol-burn 2>/dev/null; systemctl reset-failed hcol-burn 2>/dev/null; systemd-run --quiet --unit=hcol-burn -p CPUQuota=20% -p MemoryMax=64M -p PrivateNetwork=yes -p PrivateTmp=yes python3 -c \"while True: pass\"; sleep 10; echo \"\$ hostdiag hcol-burn (LXD container valkey)\"; hostdiag hcol-burn; systemctl stop hcol-burn"' > $P/logs/hostdiag.txt
  rem 'S=/opt/hcol/secrets.json; echo "== PostgreSQL"; lxc exec pg-primary -- runuser -u postgres -- psql -d ops -Xc "select version()" -c "select count(*) heartbeat_rows, max(ts) newest from heartbeat" -c "select application_name, state from pg_stat_replication" -c "select timeline_id from pg_control_checkpoint()"; echo "== pgBackRest (repo1 S3 bucket, repo2 second S3 bucket; both ap-southeast-2 this run)"; lxc exec pg-primary -- runuser -u postgres -- pgbackrest --stanza=main info; echo "== Valkey"; lxc exec valkey -- env REDISCLI_AUTH=$(jq -r .valkey_password $S) sh -c "valkey-cli INFO server | grep valkey_version; valkey-cli INFO keyspace; echo sample:hits=\$(valkey-cli GET sample:hits)"; echo "== MinIO"; lxc exec minio -- sh -c "RCLONE_NO_CHECK_CERTIFICATE=true rclone lsd fleet: && rclone --no-check-certificate lsl fleet:valkey-backups | tail -3"; echo "== MinIO mirror in the DR bucket"; /snap/bin/aws s3 ls s3://$BUCKET_SIN/minio-mirror/ --recursive | tail -3; echo "== RDS PostgreSQL (managed comparison)"; set -a; . /opt/hcol/cloud.env; set +a; PGPASSWORD="$RDS_PASSWORD" psql "host=$RDS_HOST user=hcoladmin dbname=ops sslmode=require" -Xc "select version()" -c "show ssl"' > $P/logs/data-stores.txt
  rem 'cd ansible && ANSIBLE_CONFIG=$PWD/ansible.cfg ansible-playbook -i inventories/cloud site.yml --check 2>&1 | grep -A8 "PLAY RECAP"' > $P/tests/ansible-check-cloud.txt
  rem 'set -a; . /opt/hcol/cloud.env; set +a; bash scripts/host/lab.sh helmfile diff --context 2; echo "helmfile diff exit: $?"' > $P/logs/helmfile-diff.txt
  { echo "== terragrunt run --all plan (AWS, both regions, from this PC: no drift after apply)"
    (cd infra/live && terragrunt run --all --queue-exclude-dir openstack/app --non-interactive -- plan -no-color -lock=false 2>&1 | grep -E "Plan:|No changes")
    echo; echo "== terragrunt plan (OpenStack target, on the host: no drift after apply)"
    rem 'cd infra/live/openstack/app && set -a && . /home/ubuntu/admin-openrc && set +a && TG_DOWNLOAD_DIR=/opt/hcol/tg-cache terragrunt plan -no-color -lock=false 2>&1 | grep -E "Plan:|No changes"'
  } > $P/logs/terragrunt-plan.txt
  for f in apply-infra apply-host openstack-apply ansible-run helmfile seed; do if [ -f "$C/$f.txt" ]; then redact < "$C/$f.txt" > "$P/logs/$f.txt"; fi; done
  { echo "== EC2 ($AWS_REGION)"; aws ec2 describe-instances --filters "Name=tag:Project,Values=$PROJECT" "Name=instance-state-name,Values=running" --query 'Reservations[].Instances[].[InstanceId,InstanceType,Placement.AvailabilityZone,CpuOptions.NestedVirtualization,Tags[?Key==`Name`]|[0].Value]' --output table
    echo "== EC2 ($AWS_DR_REGION)"; aws ec2 describe-instances --region "$CLOUD_DR_REGION" --filters "Name=tag:Project,Values=$PROJECT" "Name=instance-state-name,Values=running" --query 'Reservations[].Instances[].[InstanceId,InstanceType,Tags[?Key==`Name`]|[0].Value]' --output table
    echo "== EBS"; aws ec2 describe-volumes --filters "Name=tag:Project,Values=$PROJECT" --query 'Volumes[].[VolumeId,Size,VolumeType,State]' --output table
    echo "== VPCs"; for r in $(echo "$AWS_REGION $CLOUD_DR_REGION" | tr " " "\n" | sort -u); do aws ec2 describe-vpcs --region $r --filters "Name=tag:Project,Values=$PROJECT" --query 'Vpcs[].[VpcId,CidrBlock,Tags[?Key==`Name`]|[0].Value]' --output text; done
    echo "== ALB and target health"; aws elbv2 describe-load-balancers --query "LoadBalancers[?starts_with(LoadBalancerName,'hcol')].[LoadBalancerName,DNSName,State.Code]" --output table
    for tg in $(aws elbv2 describe-target-groups --query "TargetGroups[?starts_with(TargetGroupName,'hcol')].TargetGroupArn" --output text); do echo "$(basename "$(dirname "$tg")") $(aws elbv2 describe-target-health --target-group-arn "$tg" --query 'TargetHealthDescriptions[0].TargetHealth.State' --output text)"; done
    echo "== RDS"; aws rds describe-db-instances --query "DBInstances[?starts_with(DBInstanceIdentifier,'hcol')].[DBInstanceIdentifier,DBInstanceClass,Engine,EngineVersion,MultiAZ,PubliclyAccessible,DBInstanceStatus]" --output table
    echo "== S3"; for b in "$BUCKET_SYD" "$BUCKET_SIN"; do echo "$b: $(aws s3 ls "s3://$b" --recursive --summarize | tail -2 | tr '\n' ' ')"; done
    echo "== IAM"; aws iam list-roles --query "Roles[?starts_with(RoleName,'hcol')].RoleName" --output text
    echo "== CloudWatch Logs: DR witness in $AWS_DR_REGION (latest event)"
    MSYS_NO_PATHCONV=1 aws logs filter-log-events --region "$CLOUD_DR_REGION" --log-group-name "$WITNESS_LOG_GROUP" --max-items 50 --query 'events[-1].message' --output text 2>&1 | head -40
  } 2>&1 | redact | sed "s/$ALB_DNS/<alb-dns>/g" > $P/resources.txt
  T="$LOCAL/drill-window"; bash scripts/remote.sh 'jq -r "\(.destroyed_at) \(.first_write_after.t)" /opt/hcol/dr/drill.json' 60 > "$T" || true
  read -r D0 D1 < "$T" || true
  FROM=$(python -c "print(int(float('${D0:-0}')*1000)-120000)"); TO=$(python -c "print(int(float('${D1:-0}')*1000)+240000)")
  A="http://$ALB_DNS"
  spec "$A:3000/d/hcol-fleet/x?orgId=1&from=now-30m&to=now&kiosk|$(winpath "$ROOT/$P/screenshots/01-cloud-grafana-fleet.png")|10000" \
       "$A:5601/app/discover#/view/fleet-errors?_g=(time:(from:now-3h,to:now))|$(winpath "$ROOT/$P/screenshots/02-cloud-kibana.png")|15000" \
       "$A:3000/d/hcol-dr/x?orgId=1&from=$FROM&to=$TO&kiosk|$(winpath "$ROOT/$P/screenshots/03-cloud-grafana-dr-drill.png")|10000" \
       "$A:30080/|$(winpath "$ROOT/$P/screenshots/04-cloud-sample-service.png")|2000" > "$LOCAL/shots-phase2.json"
  shoot "$(winpath "$LOCAL/shots-phase2.json")"
fi
echo "proof captured for $PHASE"

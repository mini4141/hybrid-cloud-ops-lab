#!/usr/bin/env bash
# Phase 2: build the lab in AWS from this PC. Stages can be re-run one by one:
#   scripts/deploy.sh [all|infra|host|bootstrap|lab|openstack]
# infra: Terragrunt for both regions (everything except the big host) | host: the m8i host + ALB, last
# bootstrap: ship the repo to the host (S3 + SSM) | lab: LXD fleet, observability, MicroShift, Ansible, Helmfile
# openstack: wait for Sunbeam, then Terragrunt for the OpenStack target on the host
. "$(dirname "$0")/env.sh"
cd "$ROOT"
STAGE="${1:-all}"
R="$LOCAL/reports/cloud"; mkdir -p "$R"
tg() { (cd infra/live && terragrunt "$@"); }

preflight() {
  aws sts get-caller-identity --query Arn --output text | sed -E 's/[0-9]{12}/<account-id>/'
  export OPERATOR_IP="${OPERATOR_IP:-$(curl -fsS https://checkip.amazonaws.com | tr -d '[:space:]')}"
  echo "OPERATOR_IP=$OPERATOR_IP" > "$LOCAL/operator.env"
}

outputs() {
  local h s y r w
  h=$(cd infra/live/ap-southeast-2/host && terragrunt output -json 2>/dev/null)
  s=$(cd infra/live/ap-southeast-2/backup && terragrunt output -json)
  if [ "$DR_REGION_ENABLED" = true ]; then y=$(cd infra/live/ap-southeast-1/backup && terragrunt output -json); w=$(cd infra/live/ap-southeast-1/witness && terragrunt output -json)
  else y=$(cd infra/live/ap-southeast-2/backup-dr && terragrunt output -json); w=$(cd infra/live/ap-southeast-2/witness && terragrunt output -json); fi
  r=$(cd infra/live/ap-southeast-2/rds && terragrunt output -json)
  python - "$h" "$s" "$y" "$r" "$w" <<'PY' | tr -d '\r' > "$LOCAL/cloud.env"
import json, sys
h, s, y, r, w = [json.loads(x) if x.strip() else {} for x in sys.argv[1:]]
v = lambda d, k: d.get(k, {}).get("value", "")
print(f"HOST_ID={v(h,'instance_id')}\nALB_DNS={v(h,'alb_dns')}\nBUCKET_SYD={v(s,'bucket')}\nBUCKET_SIN={v(y,'bucket')}")
print(f"DR_REGION={__import__('os').environ['CLOUD_DR_REGION']}")
print(f"RDS_ENDPOINT={v(r,'endpoint')}\nRDS_PASSWORD={v(r,'password')}\nWITNESS_ID={v(w,'instance_id')}\nWITNESS_LOG_GROUP=/hcol/hcol-dr-witness")
PY
  cat "$LOCAL/cloud.env" | grep -v PASSWORD
}

infra() {
  [ -f "$LOCAL/cloud-window-start" ] || date -u +%FT%TZ > "$LOCAL/cloud-window-start"
  log "terragrunt run --all apply (both regions; the lab host comes last)"
  local skip=(--queue-exclude-dir openstack/app --queue-exclude-dir ap-southeast-2/host)
  [ "$DR_REGION_ENABLED" = true ] || skip+=(--queue-exclude-dir "ap-southeast-1/*")
  [ "$DR_REGION_ENABLED" = true ] && skip+=(--queue-exclude-dir ap-southeast-2/backup-dr --queue-exclude-dir ap-southeast-2/witness)
  tg run --all "${skip[@]}" --non-interactive -- apply -auto-approve -no-color 2>&1 | tee "$R/apply-infra.txt" | grep -E "Apply complete|Error" || true
  grep -q "Error" "$R/apply-infra.txt" && return 1 || true
}

host() {
  log "terragrunt apply: lab host ($HOST_INSTANCE_TYPE) and ALB"
  (cd infra/live/ap-southeast-2/host && terragrunt apply -auto-approve -no-color --non-interactive) 2>&1 | tee "$R/apply-host.txt" | grep -E "Apply complete|Error" || true
  grep -q "Error" "$R/apply-host.txt" && return 1 || true
  outputs
}

bootstrap() {
  . "$LOCAL/cloud.env"
  log "ship the repository and the generated values to the host (S3 + SSM)"
  git archive --format=tar.gz -o "$LOCAL/repo.tar.gz" HEAD
  python - "$LOCAL/cloud.env" <<'PY' | tr -d '\r' > "$LOCAL/cloud-vars.json"
import json, sys
env = dict(l.strip().split("=", 1) for l in open(sys.argv[1]) if "=" in l)
print(json.dumps({"bucket_syd": env["BUCKET_SYD"], "bucket_sin": env["BUCKET_SIN"], "dr_region": env["DR_REGION"], "rds_endpoint": env["RDS_ENDPOINT"]}))
PY
  for f in repo.tar.gz cloud-vars.json secrets.json cloud.env; do aws s3 cp --only-show-errors "$LOCAL/$f" "s3://$BUCKET_SYD/bootstrap/$f"; done
  log "waiting for SSM registration"
  for _ in $(seq 1 60); do
    [ "$(aws ssm describe-instance-information --filters "Key=InstanceIds,Values=$HOST_ID" --query 'length(InstanceInformationList)' --output text)" = 1 ] && break; sleep 10
  done
  bash scripts/remote.sh "for i in \$(seq 1 120); do [ -f /var/lib/hcol-cloud-init.done ] && break; sleep 10; done; ls /var/lib/hcol-cloud-init.done
    mkdir -p /opt/hcol/repo && cd /opt/hcol
    for f in repo.tar.gz cloud-vars.json secrets.json cloud.env; do /snap/bin/aws s3 cp --only-show-errors s3://$BUCKET_SYD/bootstrap/\$f /opt/hcol/\$f; done
    chmod 600 secrets.json cloud.env; rm -rf repo && mkdir repo && tar -xzf repo.tar.gz -C repo
    echo RDS_HOST=$RDS_ENDPOINT >> cloud.env; echo synced \$(git -C repo log -1 2>/dev/null || ls repo | wc -l) files" 1500
}

sync() {  # ship the current commit to the host again (after a fix)
  . "$LOCAL/cloud.env"
  git archive --format=tar.gz -o "$LOCAL/repo.tar.gz" HEAD
  aws s3 cp --only-show-errors "$LOCAL/repo.tar.gz" "s3://$BUCKET_SYD/bootstrap/repo.tar.gz"
  bash scripts/remote.sh "cd /opt/hcol && /snap/bin/aws s3 cp --only-show-errors s3://$BUCKET_SYD/bootstrap/repo.tar.gz repo.tar.gz && tar -xzf repo.tar.gz -C repo && echo synced $(git rev-parse --short HEAD)" 300
}

lab() {
  for s in fleet obs microshift forward; do log "host: $s"; bash scripts/remote.sh "bash scripts/host/lab.sh $s" 2400 | tee "$R/lab-$s.txt"; done
  log "host: Ansible over the LXD fleet"
  bash scripts/remote.sh "bash scripts/host/lab.sh ansible" 2400 | tee "$R/ansible-run.txt" | grep -A8 "PLAY RECAP"
  log "host: Helmfile diff + sync on MicroShift"
  bash scripts/remote.sh "set -a; . /opt/hcol/cloud.env; set +a; bash scripts/host/lab.sh helmfile diff --context 2; bash scripts/host/lab.sh helmfile sync" 2400 | tee "$R/helmfile.txt" | tail -15
  log "host: demo data (heartbeat, traffic, snapshots, Kibana objects)"
  bash scripts/remote.sh "bash scripts/host/lab.sh seed" 900 | tee "$R/seed.txt" | tail -5
}

openstack() {
  log "host: OpenStack target (waits for Sunbeam)"
  bash scripts/remote.sh "bash scripts/host/lab.sh openstack plan -no-color && bash scripts/host/lab.sh openstack apply -auto-approve -no-color" 3500 | tee "$R/openstack-apply.txt" | tail -25
}

case "$STAGE" in
  all) preflight; infra; host; bootstrap; lab; openstack ;;
  infra|host) preflight; "$STAGE" ;;
  bootstrap|sync|lab|openstack|outputs) "$STAGE" ;;
  *) echo "unknown stage $STAGE"; exit 2 ;;
esac

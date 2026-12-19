#!/usr/bin/env bash
# Phase 3: destroy everything, safe to re-run. Order: OpenStack resources (on the host, through SSM) ->
# the lab host (biggest cost first) -> empty both buckets -> terragrunt run --all destroy for both regions.
. "$(dirname "$0")/env.sh"
cd "$ROOT"
R="$LOCAL/reports/cloud"; mkdir -p "$R"
[ -f "$LOCAL/cloud.env" ] && . "$LOCAL/cloud.env" || true
[ -f "$LOCAL/operator.env" ] && . "$LOCAL/operator.env" && export OPERATOR_IP || true
{
if [ -n "${HOST_ID:-}" ] && [ "$(aws ec2 describe-instances --instance-ids "$HOST_ID" --query 'Reservations[0].Instances[0].State.Name' --output text 2>/dev/null)" = running ]; then
  log "OpenStack target first (terragrunt destroy on the host)"
  bash scripts/remote.sh "test -f /home/ubuntu/admin-openrc && test -d /opt/hcol/tg-cache && bash scripts/host/lab.sh openstack destroy -auto-approve -no-color || echo 'no OpenStack state'" 1800 | tail -5 || true
fi
log "lab host and ALB"
(cd infra/live/ap-southeast-2/host && terragrunt destroy -auto-approve -no-color --non-interactive) 2>&1 | grep -E "Destroy complete|Error" || true
for b in "${BUCKET_SYD:-}" "${BUCKET_SIN:-}"; do
  [ -n "$b" ] && aws s3 rm "s3://$b" --recursive --only-show-errors 2>/dev/null && log "emptied $b" || true
done
log "terragrunt run --all destroy (both regions)"
skip=(--queue-exclude-dir openstack/app); [ "$DR_REGION_ENABLED" = true ] || skip+=(--queue-exclude-dir "ap-southeast-1/*")
(cd infra/live && terragrunt run --all "${skip[@]}" --non-interactive -- destroy -auto-approve -no-color) 2>&1 | grep -E "Destroy complete|Error" || true
} 2>&1 | tee "$R/destroy.txt"

#!/usr/bin/env bash
# Run a shell script on the lab host through SSM Run Command (no SSH). Output is stored in the backup bucket
# and printed here. Usage: scripts/remote.sh '<bash commands>' [timeout_seconds]
. "$(dirname "$0")/env.sh"
. "$LOCAL/cloud.env"
CMD="$1"; TIMEOUT="${2:-1800}"
B64=$(printf '%s\n' "set -o pipefail; export HOME=/root KUBECONFIG=/root/.kube/microshift; cd /opt/hcol/repo 2>/dev/null || true; $CMD" | base64 -w0)
REQ="$LOCAL/ssm-request.json"
python - "$HOST_ID" "$B64" "$TIMEOUT" "$BUCKET_SYD" > "$REQ" <<'PY'
import json, sys
iid, b64, t, bucket = sys.argv[1:]
print(json.dumps({"InstanceIds": [iid], "DocumentName": "AWS-RunShellScript", "TimeoutSeconds": 600,
  "Parameters": {"commands": [f"echo {b64} | base64 -d > /tmp/hcol-cmd.sh && bash /tmp/hcol-cmd.sh"], "executionTimeout": [t]},
  "OutputS3BucketName": bucket, "OutputS3KeyPrefix": "ssm-output"}))
PY
ID=$(aws ssm send-command --region "$AWS_REGION" --cli-input-json "file://$(winpath "$REQ")" --query Command.CommandId --output text)
STATUS=Pending
while :; do
  sleep 5
  STATUS=$(aws ssm get-command-invocation --region "$AWS_REGION" --command-id "$ID" --instance-id "$HOST_ID" --query Status --output text 2>/dev/null || echo Pending)
  case "$STATUS" in Pending|InProgress|Delayed) continue ;; *) break ;; esac
done
P="ssm-output/$ID/$HOST_ID/awsrunShellScript/0.awsrunShellScript"
aws s3 cp --region "$AWS_REGION" "s3://$BUCKET_SYD/$P/stdout" - 2>/dev/null || true
aws s3 cp --region "$AWS_REGION" "s3://$BUCKET_SYD/$P/stderr" - 2>/dev/null | tail -20 >&2 || true
[ "$STATUS" = Success ]

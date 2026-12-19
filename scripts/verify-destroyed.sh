#!/usr/bin/env bash
# Phase 3 check: nothing tagged Project=hybrid-cloud-ops-lab remains in either region, plus direct checks for
# EC2 instances, EBS volumes, load balancers, RDS instances and S3 buckets. Exits non-zero if anything billable remains.
. "$(dirname "$0")/env.sh"
LEFT=0
REGIONS="$AWS_REGION"; [ "$DR_REGION_ENABLED" = true ] && REGIONS="$AWS_REGION $AWS_DR_REGION"
echo "regions checked: $REGIONS (ap-southeast-1 is denied by the account SCP unless DR_REGION_ENABLED=true)"
for region in $REGIONS; do
  echo "== $region: tagging API (Project=$PROJECT)"
  arns=$(aws resourcegroupstaggingapi get-resources --region "$region" --tag-filters "Key=Project,Values=$PROJECT" --query 'ResourceTagMappingList[].ResourceARN' --output text)
  for a in $arns; do
    # The tag index lags: confirm each hit with a direct call before counting it.
    case "$a" in
      arn:aws:ec2:*:instance/*) s=$(aws ec2 describe-instances --region "$region" --instance-ids "${a##*/}" --query 'Reservations[0].Instances[0].State.Name' --output text 2>/dev/null || echo gone)
        [ "$s" = terminated ] || [ "$s" = gone ] && echo "  stale index: $a ($s)" || { echo "  LEFT: $a ($s)"; LEFT=1; } ;;
      arn:aws:ec2:*:volume/*) aws ec2 describe-volumes --region "$region" --volume-ids "${a##*/}" >/dev/null 2>&1 && { echo "  LEFT: $a"; LEFT=1; } || echo "  stale index: $a" ;;
      arn:aws:s3:::*) aws s3api head-bucket --bucket "${a##*:::}" >/dev/null 2>&1 && { echo "  LEFT: $a"; LEFT=1; } || echo "  stale index: $a" ;;
      arn:aws:rds:*) aws rds describe-db-instances --region "$region" --db-instance-identifier "${a##*:db:}" >/dev/null 2>&1 && { echo "  LEFT: $a"; LEFT=1; } || echo "  stale index: $a" ;;
      arn:aws:elasticloadbalancing:*) aws elbv2 describe-load-balancers --region "$region" --load-balancer-arns "$a" >/dev/null 2>&1 && { echo "  LEFT: $a"; LEFT=1; } || echo "  stale index: $a" ;;
      *) echo "  other (not billable on its own, listed for review): $a" ;;
    esac
  done
  echo "== $region: direct checks"
  echo "  EC2 instances (not terminated): $(aws ec2 describe-instances --region "$region" --filters "Name=tag:Project,Values=$PROJECT" "Name=instance-state-name,Values=pending,running,stopping,stopped,shutting-down" --query 'length(Reservations[].Instances[])' --output text)"
  echo "  EBS volumes: $(aws ec2 describe-volumes --region "$region" --filters "Name=tag:Project,Values=$PROJECT" --query 'length(Volumes)' --output text)"
  echo "  ALBs named hcol*: $(aws elbv2 describe-load-balancers --region "$region" --query "length(LoadBalancers[?starts_with(LoadBalancerName,'hcol')])" --output text)"
  echo "  RDS instances named hcol*: $(aws rds describe-db-instances --region "$region" --query "length(DBInstances[?starts_with(DBInstanceIdentifier,'hcol')])" --output text)"
  echo "  NAT gateways in hcol VPCs: $(aws ec2 describe-nat-gateways --region "$region" --filter "Name=tag:Project,Values=$PROJECT" "Name=state,Values=available,pending" --query 'length(NatGateways)' --output text)"
done
echo "== S3 buckets named hcol-backup-*: $(aws s3api list-buckets --query "length(Buckets[?starts_with(Name,'hcol-backup')])" --output text)"
c=$(aws ec2 describe-instances --region "$AWS_REGION" --filters "Name=tag:Project,Values=$PROJECT" "Name=instance-state-name,Values=pending,running,stopping,stopped" --query 'length(Reservations[].Instances[])' --output text)
d=$([ "$CLOUD_DR_REGION" = "$AWS_REGION" ] && echo 0 || aws ec2 describe-instances --region "$CLOUD_DR_REGION" --filters "Name=tag:Project,Values=$PROJECT" "Name=instance-state-name,Values=pending,running,stopping,stopped" --query 'length(Reservations[].Instances[])' --output text)
v=$(( $(aws ec2 describe-volumes --region "$AWS_REGION" --filters "Name=tag:Project,Values=$PROJECT" --query 'length(Volumes)' --output text) + $(aws ec2 describe-volumes --region "$CLOUD_DR_REGION" --filters "Name=tag:Project,Values=$PROJECT" --query 'length(Volumes)' --output text) ))
l=$(aws elbv2 describe-load-balancers --region "$AWS_REGION" --query "length(LoadBalancers[?starts_with(LoadBalancerName,'hcol')])" --output text)
r=$(aws rds describe-db-instances --region "$AWS_REGION" --query "length(DBInstances[?starts_with(DBInstanceIdentifier,'hcol')])" --output text)
s=$(aws s3api list-buckets --query "length(Buckets[?starts_with(Name,'hcol-backup')])" --output text)
[ $((c + d + v + l + r + s)) -eq 0 ] || LEFT=1
if [ "$LEFT" = 0 ]; then echo "RESULT: nothing billable remains"; else echo "RESULT: billable resources remain"; fi
exit $LEFT

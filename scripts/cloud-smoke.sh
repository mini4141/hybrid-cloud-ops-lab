#!/usr/bin/env bash
# Phase 2 smoke tests against the cloud endpoints. One PASS/FAIL line per check; exits non-zero on any failure.
. "$(dirname "$0")/env.sh"
. "$LOCAL/cloud.env"
FAIL=0
check() { local name="$1"; shift; if "$@" >/dev/null 2>&1; then echo "PASS $name"; else echo "FAIL $name"; FAIL=1; fi; }
app_ok() { for _ in 1 2 3 4 5; do curl -fsS "http://$ALB_DNS:30080/" | grep -q '"hits"' || return 1; done; }
check "sample service through the ALB (5 requests, counter in Valkey)" app_ok
check "sample service /healthz" curl -fsS "http://$ALB_DNS:30080/healthz"
check "Grafana health through the ALB (operator IP only)" curl -fsS "http://$ALB_DNS:3000/api/health"
check "Kibana status through the ALB (operator IP only)" curl -fsS "http://$ALB_DNS:5601/api/status"
bash scripts/remote.sh 'bash scripts/host/smoke.sh' 600 | sed 's/\r//' | tee "$LOCAL/reports/cloud/smoke-remote.txt"
grep -q FAIL "$LOCAL/reports/cloud/smoke-remote.txt" && FAIL=1
exit $FAIL

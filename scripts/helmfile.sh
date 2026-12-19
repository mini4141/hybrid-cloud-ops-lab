#!/usr/bin/env bash
# Run helmfile (with helm and helm-diff) from the official image against kind.
# Usage: scripts/helmfile.sh <env> <helmfile args...>    e.g. scripts/helmfile.sh local diff
. "$(dirname "$0")/env.sh"
ENVIRONMENT="$1"; shift
KCFG="${HELMFILE_KUBECONFIG:-$LOCAL/kubeconfig-internal}"
. "$LOCAL/secrets.env"
# The credentials Secret is created here (not in Git) from the generated local secrets.
if [ "${SKIP_SECRET:-0}" != 1 ]; then
  KUBECONFIG="$(winpath "$KUBECONFIG_LOCAL")" kubectl create namespace hcol --dry-run=client -o yaml | KUBECONFIG="$(winpath "$KUBECONFIG_LOCAL")" kubectl apply -f - >/dev/null
  KUBECONFIG="$(winpath "$KUBECONFIG_LOCAL")" kubectl -n hcol create secret generic fleet-credentials \
    --from-literal=valkey-password="$VALKEY_PASSWORD" --from-literal=pg-exporter-password="$PG_EXPORTER_PASSWORD" \
    --dry-run=client -o yaml | KUBECONFIG="$(winpath "$KUBECONFIG_LOCAL")" kubectl apply -f - >/dev/null
fi
MSYS_NO_PATHCONV=1 docker run --rm --network "$NETWORK" \
  -v "$(winpath "$ROOT/deploy"):/wd" -w /wd \
  -v "$(winpath "$KCFG"):/kube/config:ro" -e KUBECONFIG=/kube/config \
  -v "$(winpath "$LOCAL/helm-cache"):/root/.cache/helm" \
  "$HELMFILE_IMAGE" helmfile -e "$ENVIRONMENT" "$@"

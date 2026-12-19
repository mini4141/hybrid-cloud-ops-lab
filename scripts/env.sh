#!/usr/bin/env bash
# Shared environment for every script: names, versions, repo-local caches, AWS profile.
set -euo pipefail
ROOT="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
export ROOT
[ -f "$ROOT/.env" ] && set -a && . "$ROOT/.env" && set +a
export PROJECT=hybrid-cloud-ops-lab SLUG=hcol
export COMPOSE_PROJECT_NAME=hcol
export AWS_PROFILE="${AWS_PROFILE:-deployer}"
export AWS_REGION="${AWS_REGION:-ap-southeast-2}" AWS_DR_REGION="${AWS_DR_REGION:-ap-southeast-1}"
# The account SCP denies ap-southeast-1: cloud runs keep the DR bucket and witness in ap-southeast-2 unless this is true.
export DR_REGION_ENABLED="${DR_REGION_ENABLED:-false}"
if [ "$DR_REGION_ENABLED" = true ]; then export CLOUD_DR_REGION="$AWS_DR_REGION" DR_UNITS="ap-southeast-1"; else export CLOUD_DR_REGION="$AWS_REGION" DR_UNITS="ap-southeast-2"; fi
export HOST_INSTANCE_TYPE="${HOST_INSTANCE_TYPE:-m8i.4xlarge}"
export KIND_CLUSTER=hcol NETWORK=hcol
export LOCAL="$ROOT/.local"
mkdir -p "$LOCAL/reports" "$LOCAL/bin"
# Pinned tool versions (downloaded into .local/bin or run as containers).
export TERRAGRUNT_VERSION=v1.2.4 HELMFILE_IMAGE=ghcr.io/helmfile/helmfile:v1.9.0 GITLAB_CI_LOCAL_VERSION=4.78.0
# Caches stay inside the repo so cleanup removes exactly what this project made.

export TG_DOWNLOAD_DIR="$LOCAL/terragrunt-cache" TG_PROVIDER_CACHE_DIR="$LOCAL/tg-provider-cache"
export UV_CACHE_DIR="$LOCAL/uv-cache" npm_config_cache="$LOCAL/npm-cache"

export KUBECONFIG_LOCAL="$LOCAL/kubeconfig-kind"
export PATH="$LOCAL/bin:$PATH"
[ -f "$LOCAL/secrets.env" ] && set -a && . "$LOCAL/secrets.env" && set +a
# Windows tools need Windows paths for file arguments.
winpath() { if command -v cygpath >/dev/null 2>&1; then cygpath -m "$1"; else echo "$1"; fi; }
log() { printf '[%s] %s\n' "$(date -u +%H:%M:%S)" "$*" >&2; }
dexec() { MSYS_NO_PATHCONV=1 docker exec "$@"; }

#!/usr/bin/env bash
# Stop the local lab and remove everything it created (containers, volumes, kind cluster, network).
. "$(dirname "$0")/env.sh"
cd "$ROOT"
docker rm -f hcol-heartbeat hcol-traffic >/dev/null 2>&1 || true
docker compose down -v --remove-orphans
kind delete cluster --name "$KIND_CLUSTER" 2>/dev/null || true
docker network rm "$NETWORK" >/dev/null 2>&1 || true

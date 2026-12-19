#!/usr/bin/env bash
# Start the local lab: images, kind (MicroShift stand-in), fleet + observability (Compose),
# Ansible on the fleet, Helmfile on kind, Kibana/Grafana objects, demo data.
. "$(dirname "$0")/env.sh"
cd "$ROOT"
bash scripts/secrets.sh; . "$LOCAL/secrets.env"
export GRAFANA_ADMIN_PASSWORD
log "images"
docker build -q -t hcol-fleet:1 fleet >/dev/null
docker build -q -t hcol-ansible:1 ansible >/dev/null
docker build -q -t hcol-tools:1 tools >/dev/null

docker network inspect "$NETWORK" >/dev/null 2>&1 || docker network create --label hcol.project=$PROJECT "$NETWORK" >/dev/null
if ! kind get clusters 2>/dev/null | grep -qx "$KIND_CLUSTER"; then
  log "kind cluster $KIND_CLUSTER"
  kind create cluster --name "$KIND_CLUSTER" --config deploy/kind.yaml --kubeconfig "$(winpath "$KUBECONFIG_LOCAL")" --wait 120s
fi
docker network connect "$NETWORK" "$KIND_CLUSTER-control-plane" 2>/dev/null || true
kind get kubeconfig --internal --name "$KIND_CLUSTER" > "$LOCAL/kubeconfig-internal"

log "compose up"
docker compose up -d --quiet-pull
log "ansible: configure the fleet"
bash scripts/ansible.sh ansible-playbook -i inventories/local site.yml | tee "$LOCAL/reports/ansible-run.txt"
log "helmfile sync (kind)"
bash scripts/helmfile.sh local sync | tail -20
bash scripts/seed.sh
log "lab is up: Grafana http://127.0.0.1:13000  Kibana http://127.0.0.1:15601  sample service http://127.0.0.1:18080"

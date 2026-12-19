#!/usr/bin/env bash
# Runs ON the AWS lab host (as root, through SSM Run Command). The repository is synced to /opt/hcol/repo.
# Usage: lab.sh <step>   steps: fleet | obs | microshift | forward | ansible | helmfile | seed | openstack | status
set -euo pipefail
REPO=/opt/hcol/repo
# MicroShift has its own kubeconfig: /root/.kube/config belongs to Sunbeam's Kubernetes on the same host.
export KUBECONFIG=/root/.kube/microshift
cd "$REPO"
. /opt/hcol/cloud.env   # bucket names, regions, RDS endpoint (written by scripts/deploy.sh)
log() { printf '[%s] %s\n' "$(date -u +%T)" "$*"; }
ip_of() { lxc list "$1" --format json | jq -r '.[0].state.network | (.eth0 // .enp5s0).addresses[] | select(.family=="inet") | .address' | head -1; }
wait_ip() { for _ in $(seq 1 90); do ip=$(ip_of "$1" 2>/dev/null || true); [ -n "$ip" ] && { echo "$ip"; return; }; sleep 2; done; return 1; }
in_vm() { lxc exec microshift -- bash -c "$1"; }

fleet() {
  # .lxd names resolve on the host too
  resolvectl dns fleetbr0 10.80.0.1 && resolvectl domain fleetbr0 '~lxd' || true
  sysctl -w vm.max_map_count=262144 >/dev/null
  for c in pg-primary pg-replica valkey minio; do
    lxc info "$c" >/dev/null 2>&1 || lxc launch ubuntu:24.04 "$c" -c limits.memory=2GiB -c limits.cpu=2
  done
  lxc info obs >/dev/null 2>&1 || lxc launch ubuntu:24.04 obs -c security.nesting=true -c security.privileged=true -c limits.memory=8GiB
  lxc info microshift >/dev/null 2>&1 || lxc launch ubuntu:24.04 microshift --vm -c limits.cpu=4 -c limits.memory=10GiB -d root,size=50GiB
  for c in pg-primary pg-replica valkey minio obs; do
    lxc exec "$c" -- cloud-init status --wait >/dev/null || true
    log "$c $(wait_ip "$c")"
  done
}

obs() {
  lxc exec obs -- bash -c 'command -v docker >/dev/null || (apt-get update -q && DEBIAN_FRONTEND=noninteractive apt-get install -y -q docker.io docker-compose-v2 >/dev/null)'
  lxc exec obs -- mkdir -p /opt/obs
  tar -C "$REPO" -cf - compose.yaml compose.cloud.yaml observability | lxc exec obs -- tar -C /opt/obs -xf -
  lxc exec obs -- bash -c 'cd /opt/obs && docker compose -p hcol -f compose.yaml -f compose.cloud.yaml up -d --quiet-pull victoriametrics grafana elasticsearch logstash kibana'
  log "observability up in container obs ($(ip_of obs))"
}

microshift() {
  for _ in $(seq 1 90); do lxc exec microshift -- true 2>/dev/null && break; sleep 3; done
  in_vm 'cloud-init status --wait >/dev/null || true; command -v docker >/dev/null || (apt-get update -q && DEBIAN_FRONTEND=noninteractive apt-get install -y -q docker.io socat >/dev/null)'
  in_vm 'test -x /usr/local/bin/minc || curl -fsSL -o /usr/local/bin/minc https://github.com/minc-org/minc/releases/download/v0.2.0/minc_linux_amd64 && chmod +x /usr/local/bin/minc'
  in_vm 'minc status 2>/dev/null | grep -q "\"apiserver\": \"running\"" || (minc config set provider docker && minc config set disable-overlay-cache true && minc create)'
  in_vm 'minc status'
  in_vm 'mkdir -p /root/.kube && minc generate-kubeconfig >/dev/null 2>&1; ls /root/.kube; true'
  # NodePorts live inside the MicroShift container: forward them on the VM.
  # NodePorts, the API (6443) and the OpenShift router (80, as 9080) live in the MicroShift container; MINC
  # publishes only on 127.0.0.1, so forward them from the VM's own address.
  in_vm 'cip=$(docker inspect -f "{{range .NetworkSettings.Networks}}{{.IPAddress}}{{end}}" microshift);
    vip=$(ip -4 -o addr show enp5s0 | awk "{print \$4}" | cut -d/ -f1);
    for pair in 30080:30080 30187:30187 30121:30121 30188:30188 6443:6443 9080:80; do
      p=${pair%%:*}; t=${pair#*:}
      cat > /etc/systemd/system/fwd-$p.service <<UNIT
[Unit]
Description=Forward $p to MicroShift $t
[Service]
ExecStart=/usr/bin/socat TCP-LISTEN:$p,bind=$vip,fork,reuseaddr TCP:$cip:$t
Restart=always
[Install]
WantedBy=multi-user.target
UNIT
      systemctl daemon-reload; systemctl enable fwd-$p >/dev/null 2>&1; systemctl restart fwd-$p; done; echo "MicroShift container $cip, VM $vip"'
  vmip=$(wait_ip microshift)
  mkdir -p /root/.kube
  lxc file pull microshift/root/.kube/config /root/.kube/microshift-raw
  python3 - "$vmip" <<'PY'
import sys, yaml
c = yaml.safe_load(open("/root/.kube/microshift-raw"))
for cl in c["clusters"]:
    cl["cluster"]["server"] = f"https://{sys.argv[1]}:6443"
    cl["cluster"].pop("certificate-authority-data", None)
    cl["cluster"]["insecure-skip-tls-verify"] = True
yaml.safe_dump(c, open("/root/.kube/microshift", "w"))
PY
  KUBECONFIG=/root/.kube/microshift kubectl get nodes -o wide
}

forward() {
  # Host ports behind the ALB: app (MicroShift NodePort), Grafana and Kibana (obs container).
  vmip=$(ip_of microshift); obsip=$(ip_of obs)
  for spec in "30080:$vmip:30080" "3000:$obsip:3000" "5601:$obsip:5601"; do
    p=${spec%%:*}
    cat > /etc/systemd/system/alb-$p.service <<UNIT
[Unit]
Description=ALB target port $p
[Service]
ExecStart=/usr/bin/socat TCP-LISTEN:$p,fork,reuseaddr TCP:${spec#*:}
Restart=always
[Install]
WantedBy=multi-user.target
UNIT
    systemctl daemon-reload; systemctl restart "alb-$p"; systemctl enable "alb-$p" >/dev/null 2>&1
  done
  log "forwarders: $(systemctl is-active alb-30080 alb-3000 alb-5601 | tr '\n' ' ')"
}

ansible_run() {
  cd "$REPO/ansible"
  ANSIBLE_CONFIG=$REPO/ansible/ansible.cfg ansible-playbook -i inventories/cloud site.yml "$@"
}

helmfile_run() {
  kubectl create namespace hcol --dry-run=client -o yaml | kubectl apply -f - >/dev/null
  kubectl -n hcol create secret generic fleet-credentials --from-literal=valkey-password="$(jq -r .valkey_password /opt/hcol/secrets.json)" \
    --from-literal=pg-exporter-password="$(jq -r .pg_exporter_password /opt/hcol/secrets.json)" --from-literal=rds-password="$RDS_PASSWORD" \
    --dry-run=client -o yaml | kubectl apply -f - >/dev/null
  # MicroShift (OpenShift SCCs): the exporters and the sample service run as non-root with any UID.
  kubectl -n hcol create rolebinding hcol-nonroot --clusterrole=system:openshift:scc:nonroot-v2 --group=system:serviceaccounts:hcol --dry-run=client -o yaml | kubectl apply -f - >/dev/null
  cd "$REPO/deploy"
  helmfile -e cloud "$@"
}

openstack() {
  for _ in $(seq 1 360); do [ -f /var/lib/hcol-sunbeam.finished ] && break; sleep 10; done
  [ -f /var/lib/hcol-sunbeam.done ] || { log "Sunbeam not finished"; tail -30 /var/log/hcol-sunbeam.log; return 1; }
  set -a; . /home/ubuntu/admin-openrc; set +a
  test -f /opt/hcol/cirros.img || curl -fsSL -o /opt/hcol/cirros.img https://download.cirros-cloud.net/0.6.3/cirros-0.6.3-x86_64-disk.img
  cd "$REPO/infra/live/openstack/app"
  TG_DOWNLOAD_DIR=/opt/hcol/tg-cache terragrunt "$@"
}

seed() {
  # Heartbeat writer and steady traffic run on the host as transient systemd units.
  APP_PW=$(jq -r .pg_app_password /opt/hcol/secrets.json)
  systemctl is-active -q hcol-heartbeat || { systemctl reset-failed hcol-heartbeat 2>/dev/null || true
    systemd-run --unit hcol-heartbeat python3 -u "$REPO/tools/heartbeat.py" \
      --dsn "host=pg-primary.lxd dbname=ops user=hcol password=$APP_PW" --log /var/log/hcol-heartbeat.jsonl --vm-url http://obs.lxd:8428; }
  systemctl is-active -q hcol-traffic || { systemctl reset-failed hcol-traffic 2>/dev/null || true
    systemd-run --unit hcol-traffic bash -c 'while true; do curl -s -o /dev/null http://microshift.lxd:30080/; sleep 1; done'; }
  for _ in 1 2 3 4 5; do curl -s http://microshift.lxd:30080/; echo; done
  lxc exec valkey -- systemctl start valkey-backup.service
  lxc exec minio -- systemctl start fleet-mirror.service
  bash "$REPO/scripts/kibana-setup.sh" http://obs.lxd:5601
}

status() {
  lxc list -c nst4 --format compact
  systemctl is-active hcol-sunbeam || true; tail -3 /var/log/hcol-sunbeam.log 2>/dev/null || true
  free -g | head -2; df -h / | tail -1
}

step="$1"; shift || true
case "$step" in
  fleet) fleet ;; obs) obs ;; microshift) microshift ;; forward) forward ;;
  seed) seed ;;
  ansible) ansible_run "$@" ;; helmfile) helmfile_run "$@" ;; openstack) openstack "$@" ;; status) status ;;
  *) echo "unknown step $step"; exit 2 ;;
esac

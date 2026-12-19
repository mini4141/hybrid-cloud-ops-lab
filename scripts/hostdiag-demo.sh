#!/usr/bin/env bash
# Linux internals demo: start a CPU-bound unit capped at 20 % of a CPU and 64 MiB, in its own network and
# mount namespaces, then show what hostdiag reports for it and for the unthrottled Valkey service.
# Usage: scripts/hostdiag-demo.sh [local|cloud]
. "$(dirname "$0")/env.sh"
MODE="${1:-local}"
run() { if [ "$MODE" = local ]; then dexec hcol-valkey sh -c "$1"; else bash "$ROOT/scripts/remote.sh" "lxc exec valkey -- sh -c '$1'"; fi; }
run 'systemctl stop hcol-burn 2>/dev/null; systemctl reset-failed hcol-burn 2>/dev/null; systemd-run --quiet --unit=hcol-burn -p CPUQuota=20% -p MemoryMax=64M -p PrivateNetwork=yes -p PrivateTmp=yes python3 -c "while True: pass"; sleep 10
echo "\$ hostdiag hcol-burn   (CPUQuota=20%, MemoryMax=64M, PrivateNetwork, PrivateTmp)"; hostdiag hcol-burn
echo; echo "\$ hostdiag valkey   (no limits)"; hostdiag valkey
echo; echo "\$ uname -r; stat -fc %T /sys/fs/cgroup"; uname -r; stat -fc %T /sys/fs/cgroup
systemctl stop hcol-burn'

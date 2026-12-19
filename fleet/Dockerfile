# Local stand-in for an LXD machine: Ubuntu 24.04 with systemd as PID 1, so the same Ansible roles
# (systemd units, apt, users) run here and on the LXD fleet in AWS.
FROM ubuntu:24.04
ENV container=docker DEBIAN_FRONTEND=noninteractive
RUN apt-get update && apt-get install -y --no-install-recommends systemd systemd-sysv dbus python3 python3-apt sudo ca-certificates curl gnupg iproute2 procps \
 && rm -rf /var/lib/apt/lists/* \
 && systemctl mask systemd-logind.service getty.target console-getty.service systemd-udevd.service systemd-modules-load.service sys-kernel-config.mount
STOPSIGNAL SIGRTMIN+3
CMD ["/sbin/init"]

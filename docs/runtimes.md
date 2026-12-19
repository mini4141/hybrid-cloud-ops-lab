# Container runtimes in the lab

| Where | Runtime | What runs on it |
|---|---|---|
| Local (Phase 1) | Docker Engine (containerd underneath) on Docker Desktop / WSL2 | fleet hosts (systemd as PID 1), observability, the kind node |
| kind node | containerd (CRI) | sample service, exporters |
| AWS host | LXD 5.21 (system containers, liblxc) on a btrfs pool | pg-primary, pg-replica, valkey, minio, obs |
| AWS host | LXD virtual machine (QEMU/KVM, nested virtualisation on m8i) | Ubuntu 24.04 VM `microshift` |
| VM `microshift` | Docker (containerd) running the MINC container | MicroShift (OKD) |
| MicroShift | CRI-O (OpenShift's CRI) | sample service, exporters |
| OpenStack (Sunbeam) | libvirt/QEMU (nova-compute) | CirrOS server |

`hostdiag.py` reads the same cgroup v2 files on every one of them: `cpu.max`, `cpu.stat` (`nr_throttled`,
`throttled_usec`), `memory.max`, `memory.current`, `pids.*`, and compares `/proc/<pid>/ns/*` with PID 1 to show
which namespaces a service has of its own.

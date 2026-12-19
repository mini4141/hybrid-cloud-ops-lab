# Hybrid Cloud Ops Lab

**A hybrid operations lab where the database host is destroyed on purpose and comes back from backup within its SLO.**
Terragrunt, Ansible, Helmfile and GitLab CI manage a fleet of machines, a Kubernetes tier (MicroShift, the OKD-derived
single-node OpenShift) and AWS services side by side; VictoriaMetrics, Grafana and ELK watch it all.

## The problem

Real platforms mix private clouds, bare-metal machines and public cloud, and the data stores on them (SQL, key-value,
object storage) have to survive losing a host. The team needs one way to describe the infrastructure, one way to
configure machines wherever they run, observability that covers every tier, and recovery that is measured, not assumed.

## What it does

- **Infrastructure as code:** one set of Terraform modules (`aws-network`, `aws-host`, `aws-backup`, `aws-rds`,
  `openstack-app`) driven by Terragrunt with live folders per region and one for OpenStack. `terragrunt run --all plan`
  runs offline in CI with mocked dependencies and no credentials.
- **Fleet configuration:** Ansible roles `base` (sysctl, limits, journald, audit rules, no SSH), `node_exporter`,
  `filebeat`, `minio`, `postgresql` (PostgreSQL 16 + pgBackRest, streaming replica), `valkey` (Valkey 8 with RDB
  snapshots to object storage). The same roles run over the Docker connection locally and over the LXD connection in
  AWS; a second run reports zero changes.
- **Kubernetes tier:** Helmfile deploys a sample service (counts visits in Valkey) and the PostgreSQL, Valkey and RDS
  exporters; kind locally, MicroShift 4.19 (OKD, CRI-O) in an LXD virtual machine in AWS, exposed through an OpenShift
  Route and the ALB.
- **Observability:** VictoriaMetrics scrapes node, PostgreSQL, Valkey, MinIO and RDS exporters; Grafana dashboards for
  the fleet and the DR drill; Filebeat -> Logstash -> Elasticsearch -> Kibana with a saved search for errors.
- **Backup and DR:** pgBackRest to two repositories (two S3 buckets in AWS, two MinIO buckets locally), WAL archiving
  every 10 s; Valkey snapshots and a MinIO bucket mirror; SLO files per data store; runbooks.
- **Linux internals:** `hostdiag.py` reads cgroup v2 (`cpu.max`, `cpu.stat`, `memory.*`, `pids.*`) and `/proc/<pid>/ns`
  for any service.
- **CI:** `.gitlab-ci.yml` (lint, plan, ansible-check, helmfile-diff, manual apply) run with gitlab-ci-local, mirrored to
  GitHub Actions.

## Architecture

```mermaid
flowchart LR
  subgraph PC[Operator PC]
    TG[Terragrunt] ; GL[GitLab CI / gitlab-ci-local]
  end
  subgraph AWS[AWS ap-southeast-2]
    ALB[ALB :30080 public, :3000 :5601 operator only]
    subgraph HOST[EC2 m8i.4xlarge, nested virtualisation]
      AN[Ansible] --> FLEET[LXD containers: pg-primary, pg-replica, valkey, minio]
      HF[Helmfile] --> MS[LXD VM: MicroShift / OKD]
      OBS[LXD container obs: VictoriaMetrics, Grafana, Elasticsearch, Logstash, Kibana]
      SB[Sunbeam OpenStack]
    end
    S3A[(S3 backup bucket)] ; S3B[(S3 DR bucket)] ; RDS[(RDS PostgreSQL)] ; W[t3.small DR witness]
  end
  TG --> AWS
  PC -->|SSM Run Command, no SSH| HOST
  FLEET -->|pgBackRest repo1| S3A
  FLEET -->|pgBackRest repo2, MinIO mirror| S3B
  W -->|pgbackrest info -> CloudWatch Logs| S3B
  FLEET & MS & RDS -->|exporters| OBS
  FLEET -->|Filebeat| OBS
  ALB --> MS & OBS
```

## Stack -> requirement

| Requirement | How it is met | Proof |
|---|---|---|
| Linux on busy hosts, tuning | `base` role, `hostdiag.py` | [hostdiag](../proof/phase2-cloud/logs/hostdiag.txt) |
| Terraform modules + multi-region Terragrunt | `infra/modules/*`, `infra/live/*` | [plan](../proof/phase1-local/logs/terragrunt-plan.txt) |
| Ansible | six roles, idempotent | [idempotence](../proof/phase1-local/tests/ansible-idempotence.txt), [cloud run](../proof/phase2-cloud/logs/ansible-run.txt) |
| OKD / Kubernetes, Helm, Helmfile | MicroShift 4.19, kind, `deploy/helmfile.yaml.gotmpl` | [pods](../proof/phase2-cloud/logs/microshift-pods.txt) |
| VMs and bare-metal stand-ins, LXD, containerd/CRI-O | LXD containers + VM | [lxc list](../proof/phase2-cloud/logs/lxc-list.txt), [runtimes](runtimes.md) |
| AWS EC2, VPC, ALB, S3, RDS, IAM, CloudWatch Logs | `aws-*` modules | [resources](../proof/phase2-cloud/resources.txt) |
| PostgreSQL, Valkey, object storage | Ansible roles | [data stores](../proof/phase2-cloud/logs/data-stores.txt) |
| VictoriaMetrics, Grafana, ELK | `observability/` | [smoke](../proof/phase2-cloud/tests/cloud-smoke.txt) |
| Backup, DR, SLOs | pgBackRest, drill, `slo/` | [SLO report](../proof/phase2-cloud/logs/cloud-slo-report.md) |
| GitLab CI/CD | `.gitlab-ci.yml` | [gitlab-ci-local](../proof/phase1-local/logs/gitlab-ci-local.txt) |
| OpenStack as a consumer | `openstack-app` module (network, CirrOS server, volume) | validated only; see "What was hard" |

## The headline: losing the database host

A writer inserts one heartbeat row per second. The drill deletes the machine that runs the PostgreSQL primary (the
LXD container in AWS, the Docker container locally), launches an empty one, and runs the normal Ansible playbook for
that host. The `postgresql` role sees an empty host with backups in the repository, restores the latest backup with
pgBackRest and replays WAL to the end of the archive; the replica is then reseeded onto the new timeline.

| Run | RPO (objective 30 s) | RTO (objective 600 s) |
|---|---|---|
| AWS, restore from S3 | **9.0 s** (9 acknowledged rows) | **97.3 s** |
| Local, restore from MinIO | 4.0 s | 198.9 s |

RPO is bounded by `archive_timeout = 10 s`: the rows lost are those written after the last archived WAL segment.

![DR drill in AWS](../proof/phase2-cloud/screenshots/03-cloud-grafana-dr-drill.png)
![Fleet dashboard in AWS](../proof/phase2-cloud/screenshots/01-cloud-grafana-fleet.png)
![Fleet errors in Kibana](../proof/phase2-cloud/screenshots/02-cloud-kibana.png)

## What was hard

- **Three platforms on one host.** Sunbeam (OpenStack) runs its own Juju controller on LXD and its own Kubernetes.
  It refused the default `lxdbr0` bridge, its node preparation restarted LXD and left the btrfs loop pool unmounted,
  which corrupted the LXD snap until a reboot and reinstall. The fix: a `fleetbr0` bridge and a `dir` pool. Sunbeam
  also writes `/root/.kube/config`, so the first Helmfile sync landed in Sunbeam's cluster; MicroShift now has its own
  kubeconfig.
- **MicroShift outside RHEL.** MicroShift ships for RHEL/CentOS Stream; it ran through MINC (MicroShift in a
  container) with Docker inside an Ubuntu LXD VM, which needs nested virtualisation (8th-gen Intel EC2). The overlay
  layer cache is read-only with the docker provider, and the API, router and NodePorts are published on 127.0.0.1
  only, so they are forwarded from the VM address.
- **OpenStack did not make it.** The second Sunbeam attempt failed on a MicroCeph disk marked "not pristine" by the
  first one; after wiping it, the retry had not finished when the two-hour window closed, so the stack was destroyed
  without OpenStack resources. The Terraform module is validated but has not been applied.
- **Region guardrail.** The account's service control policy denies ap-southeast-1. The second-region Terragrunt units
  stay in the code and the offline plan; the DR bucket and witness ran in ap-southeast-2 for this run.
- **No SSH anywhere.** Everything on the host runs through SSM Run Command, with the repository shipped as a
  `git archive` through S3; pgBackRest and rclone in the guests use the instance role (metadata hop limit 2).
- **MinIO binaries.** Upstream community binaries are gone (HTTP 410); the lab uses the maintained PGSTY build.

## Cost

About USD 2 for the AWS run: m8i.4xlarge for about 95 minutes, 200 + 60 GB gp3, a t3.small, RDS db.t4g.micro,
one ALB and two small buckets, all destroyed after 1 h 51 min ([verify](../proof/phase3-destroy/verify-destroyed.txt)).

## Reproduce

```bash
scripts/dev-up.sh && scripts/test-all.sh            # local lab and all test layers
scripts/deploy.sh                                     # AWS (profile deployer)
bash scripts/remote.sh 'bash scripts/host/dr-drill.sh'
scripts/capture-proof.sh phase2
scripts/destroy.sh && scripts/verify-destroyed.sh
```

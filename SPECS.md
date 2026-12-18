# SPECS.md: Hybrid Cloud Ops Lab

## 1. Summary

An operations lab for a platform team that runs workloads on a private cloud, on bare metal and on AWS at the same time. **Terragrunt** drives one set of Terraform modules for AWS in two regions and for an **OpenStack** cloud. **Ansible** configures a fleet of **LXD** machines (the bare-metal stand-in) that run the data tier: PostgreSQL with pgBackRest, Valkey and MinIO. **Helmfile** deploys a sample web service and its exporters to **MicroShift** (the OKD-derived single-node OpenShift). **VictoriaMetrics** and Grafana collect metrics, **ELK** collects logs, and the pipeline runs in **GitLab CI**. A disaster-recovery drill proves the backups.

**Demo story:**
1. `terragrunt run-all plan` shows both AWS regions and the OpenStack stack.
2. Apply; Ansible configures the LXD fleet; Helmfile deploys the sample service to MicroShift.
3. Grafana shows the fleet and the data stores; Kibana shows their logs.
4. A heartbeat writer runs; destroy the PostgreSQL primary container.
5. Ansible rebuilds it and pgBackRest restores from S3; measure RPO and RTO.
6. `hostdiag.py` shows cgroup limits and namespaces of a throttled service.

## 2. Requirement coverage matrix

Each row is a requirement found in the mapped jobs, in generic words (no company names). `Covered by` points to code or config. `Proof` points to a file in `proof/`.

| Requirement | Covered by | Proof |
|---|---|---|
| Linux on high-load production hosts | Ansible base role, `tools/hostdiag.py` | `logs/hostdiag.txt` |
| Terraform modules, new and extended | `infra/modules/*` | `logs/terragrunt-plan.txt` |
| OpenStack as a consumer: VMs, networking, storage | `infra/modules/openstack-app` | `logs/openstack-resources.txt` |
| OKD or Kubernetes workloads | MicroShift, kind locally | `logs/microshift-pods.txt` |
| Helm and Helmfile | `deploy/helmfile.yaml` | `logs/helmfile-diff.txt` |
| Ansible | `ansible/roles/*` | `logs/ansible-run.txt` |
| GitLab CI/CD | `.gitlab-ci.yml` | `logs/gitlab-ci-local.txt` |
| AWS EC2, VPC, S3, RDS, ALB, IAM | `infra/modules/aws-*` | `phase2-cloud/resources.txt` |
| Virtual machines and bare metal | LXD system containers and VMs | `logs/lxc-list.txt` |
| Prometheus, VictoriaMetrics, Grafana | `observability/` | `screenshots/01-grafana-fleet.png` |
| ELK | Elasticsearch, Logstash, Kibana, Filebeat | `screenshots/02-kibana.png` |
| Linux internals: cgroups, namespaces, storage, tuning | `tools/hostdiag.py`, sysctl in base role | `logs/hostdiag.txt` |
| Multi-region infrastructure as code (Terragrunt) | `infra/live/ap-southeast-2`, `ap-southeast-1` | `logs/terragrunt-plan.txt` |
| PostgreSQL and Redis-compatible caches (Valkey) | Ansible roles | `logs/data-stores.txt` |
| Container runtimes (containerd, LXD) | LXD fleet, MicroShift CRI-O/containerd note | `docs/runtimes.md` |
| Data storage engines: SQL, NoSQL, object storage | PostgreSQL, Valkey, MinIO | `logs/data-stores.txt` |
| Backup, DR and business continuity | pgBackRest, MinIO mirror, drill | `logs/dr-drill.txt` |
| SLOs and SLAs for data platforms | `slo/*.yaml`, report | `logs/slo-report.md` |
| Automation in storage CI/CD | GitLab CI jobs for Ansible and Terraform | `logs/gitlab-ci-local.txt` |

Mapped jobs (internal, kept out of the repo): 28, 36, 41. Headline items: Linux, Terraform, OpenStack, OKD, Helmfile, Ansible, GitLab CI, AWS, VictoriaMetrics, ELK, DR.

## 3. Architecture

```mermaid
flowchart LR
  TG[Terragrunt] --> AWS1[AWS ap-southeast-2: VPC, EC2 host, ALB, S3, RDS]
  TG --> AWS2[AWS ap-southeast-1: S3 backup copy, small EC2]
  TG --> OS[OpenStack on the host: network, server, volume]
  AN[Ansible] --> LXD[LXD fleet: pg-primary, pg-replica, valkey, minio]
  HF[Helmfile] --> MS[MicroShift: sample service, exporters]
  LXD -->|pgBackRest| S3[(S3)]
  LXD & MS -->|metrics| VM[VictoriaMetrics] --> GF[Grafana]
  LXD & MS -->|Filebeat| LS[Logstash] --> ES[(Elasticsearch)] --> KB[Kibana]
  GL[GitLab CI] --> TG & AN & HF
```

## 4. Repository layout

```
infra/modules/aws-network  aws-host  aws-backup  openstack-app
infra/live/ap-southeast-2  ap-southeast-1  openstack   terragrunt.hcl
ansible/inventories/  roles/ (base, postgresql, valkey, minio, filebeat, node_exporter)
deploy/helmfile.yaml  charts/sample-service
observability/  slo/  tools/ (hostdiag.py, heartbeat.py, slo_report.py)
scripts/  docs/runbooks/  proof/   .gitlab-ci.yml
```

## 5. Features (end-to-end)

### F1: Multi-region and private-cloud IaC
- Terragrunt live folders for two AWS regions and one OpenStack target share module code; `run-all plan` and `apply`.
- **Accept:** the plan lists resources in both regions and in OpenStack.

### F2: Fleet configuration
- Ansible inventory from Terraform outputs; roles harden the hosts (sysctl, users, auditd, chrony) and install the data stores and agents.
- **Accept:** a second run reports zero changes.

### F3: Workloads on OKD-style Kubernetes
- Helmfile releases: sample service, Valkey exporter, PostgreSQL exporter; `helmfile diff` before `sync`.
- **Accept:** the sample service answers behind the ALB.

### F4: Observability
- VictoriaMetrics scrapes node, PostgreSQL, Valkey and MinIO exporters; Grafana dashboards; Filebeat to Logstash to Elasticsearch; Kibana saved search for errors.
- **Accept:** dashboards and the saved search show live data.

### F5: Backup and DR drill
- pgBackRest full plus WAL archive to S3 (MinIO locally), cross-region copy; MinIO bucket mirror; drill script measures RPO and RTO.
- **Accept:** RPO and RTO are within `slo/postgresql.yaml`.

### F6: Linux internals tool
- `hostdiag.py <service>` prints cgroup v2 cpu and memory limits, throttling counters and namespaces.
- **Accept:** a throttled container shows non-zero throttling.

## 6. Data model

- `heartbeat(id bigserial, ts timestamptz)` in PostgreSQL
- `slo/*.yaml`: `{service, objective, rpo_seconds, rto_seconds, availability}`

## 7. Interfaces

- **CLI:** `scripts/dr-drill.sh`, `tools/hostdiag.py`, `tools/slo_report.py`
- **HTTP:** sample service `/`, `/healthz`, `/metrics`; Grafana; Kibana
- **CI:** GitLab stages `lint`, `plan`, `ansible-check`, `helmfile-diff`, `apply` (manual)

## 8. Test plan

| Layer | Test |
|---|---|
| IaC | `terraform validate`, `terragrunt run-all plan` |
| Config | Ansible check mode and idempotence run against containers |
| Kubernetes | `helmfile lint` and `diff` on kind |
| Python | pytest for hostdiag parsing and the SLO report |
| CI | `gitlab-ci-local` full pipeline |
| Headline | DR drill with RPO and RTO |

## 9. Phase 1: Local

Docker containers stand in for the LXD hosts (Ansible over the docker connection); kind stands in for MicroShift; MinIO stands in for S3; VictoriaMetrics, Grafana and ELK run in Compose. OpenStack and LXD run only in Phase 2.

- [ ] `tests/`: pytest, ansible-check, helmfile-lint
- [ ] `logs/`: ansible-run, helmfile-diff, gitlab-ci-local, dr-drill (local), hostdiag, data-stores, slo-report.md
- [ ] `screenshots/01-grafana-fleet.png`, `02-kibana.png`, `03-grafana-dr-drill.png`, `04-ci.png`

## 10. Phase 2: Cloud (AWS)

| Local | AWS |
|---|---|
| Docker hosts | LXD containers and one LXD VM on the EC2 host |
| kind | MicroShift on the EC2 host |
| MinIO backups | S3 in two regions |
| none | OpenStack single node on the EC2 host |
| PostgreSQL container (managed comparison) | RDS PostgreSQL |

`scripts/deploy.sh`:
1. `terragrunt run-all apply` for the AWS regions; bootstrap the host with cloud-init (LXD, MicroStack, MicroShift).
2. `terragrunt apply` for the OpenStack target through the host's API endpoint (SSM port forward, no SSH).
3. Ansible configures the LXD fleet; Helmfile syncs MicroShift.
4. Run the DR drill and capture dashboards.

- [ ] `screenshots/01-cloud-grafana-fleet.png`, `02-cloud-kibana.png`
- [ ] `logs/openstack-resources.txt`, `logs/lxc-list.txt`, `logs/microshift-pods.txt`, `logs/cloud-dr-drill.txt`, `resources.txt`

## 11. Phase 3: Destroy

`destroy.sh` destroys the OpenStack target first, empties both S3 buckets, then `terragrunt run-all destroy`. `verify-destroyed.sh` checks both regions for no EC2 instance, EBS volume, ALB, RDS instance or S3 bucket tagged for the project.

## 12. Out of scope

No real bare metal, no OpenStack HA or Ceph, no OKD multi-node, no PagerDuty integration.

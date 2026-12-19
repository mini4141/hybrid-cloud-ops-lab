# Hybrid Cloud Ops Lab

[![ci](https://github.com/mini4141/hybrid-cloud-ops-lab/actions/workflows/ci.yml/badge.svg)](https://github.com/mini4141/hybrid-cloud-ops-lab/actions/workflows/ci.yml)

An operations lab for a platform that runs on a private cloud, on bare metal and on AWS at the same time.
**Terragrunt** drives one set of Terraform modules for AWS in two regions and for an **OpenStack** cloud;
**Ansible** configures a fleet of machines (Docker containers locally, **LXD** containers in AWS) that run
**PostgreSQL 16 + pgBackRest**, **Valkey 8** and **MinIO**; **Helmfile** deploys a sample service and the
exporters to Kubernetes (**kind** locally, **MicroShift**, the OKD-derived single-node OpenShift, in AWS);
**VictoriaMetrics + Grafana** and **ELK + Filebeat** watch it all; the pipeline is **GitLab CI** (run with
gitlab-ci-local) mirrored to GitHub Actions. The headline is a **disaster-recovery drill**: destroy the
database host, rebuild it with Ansible, restore it with pgBackRest, and measure RPO and RTO against an SLO file.

```mermaid
flowchart LR
  TG[Terragrunt] --> AWS1[AWS ap-southeast-2: VPC, EC2 host, ALB, S3, RDS, CloudWatch Logs]
  TG --> AWS2[AWS ap-southeast-1: S3 backup copy, t3.small DR witness]
  TG --> OS[OpenStack on the host: network, CirrOS server, volume]
  AN[Ansible] --> FLEET[Fleet: pg-primary, pg-replica, valkey, minio]
  HF[Helmfile] --> K8S[MicroShift / kind: sample service, exporters]
  FLEET -->|pgBackRest repo1 + repo2| S3[(S3 / MinIO)]
  FLEET & K8S -->|exporters| VM[VictoriaMetrics] --> GF[Grafana]
  FLEET -->|Filebeat| LS[Logstash] --> ES[(Elasticsearch)] --> KB[Kibana]
  GL[GitLab CI] --> TG & AN & HF
```

## Quickstart (local, Phase 1)

Needs Docker Desktop, kind, kubectl, Terraform, Python 3.12 with `uv`, Node (for Playwright and gitlab-ci-local).
Terragrunt, Helmfile, Ansible and gitlab-ci-local run from `.local/bin` or containers.

```bash
scripts/dev-up.sh        # kind + fleet + observability, Ansible, Helmfile, demo data
scripts/test-all.sh      # pytest, validate, terragrunt plan (offline), ansible check + idempotence, helmfile lint/diff, gitlab-ci-local, DR drill
scripts/dr-drill.sh      # the headline drill on its own
scripts/hostdiag-demo.sh # cgroup v2 / namespace diagnostics on a throttled unit
scripts/capture-proof.sh phase1
scripts/dev-down.sh
```

Local URLs: Grafana http://127.0.0.1:13000, Kibana http://127.0.0.1:15601, sample service http://127.0.0.1:18080.

## Cloud (Phase 2/3)

```bash
scripts/deploy.sh                 # infra -> host -> bootstrap -> lab -> openstack (stages can be run one by one)
bash scripts/remote.sh 'bash scripts/host/dr-drill.sh'   # drill on the AWS host (SSM, no SSH)
scripts/capture-proof.sh phase2
scripts/destroy.sh && scripts/verify-destroyed.sh
```

AWS profile `deployer`, region ap-southeast-2 (ap-southeast-1 for the cross-region copy). Every resource is
tagged `Project=hybrid-cloud-ops-lab`, `Ephemeral=true`. No NAT gateway, no SSH, no key pair.

## Layout

| Path | What |
|---|---|
| `infra/modules/` | `aws-network`, `aws-host` (EC2 + IAM + optional ALB), `aws-backup` (S3), `aws-rds`, `openstack-app` |
| `infra/live/` | Terragrunt: `root.hcl`, `ap-southeast-2/*`, `ap-southeast-1/*`, `openstack/app` |
| `ansible/` | roles `base`, `node_exporter`, `filebeat`, `minio`, `postgresql`, `valkey`; inventories `local` (Docker) and `cloud` (LXD) |
| `deploy/` | `helmfile.yaml.gotmpl`, charts `sample-service` and `exporter-nodeports` |
| `observability/` | VictoriaMetrics scrape configs, Grafana provisioning and dashboards, Logstash pipeline |
| `slo/`, `tools/` | SLO per data store; `heartbeat.py`, `slo_report.py`, `hostdiag.py` |
| `docs/runbooks/` | restore runbooks per data store |

Proof: [`proof/README.md`](proof/README.md). Write-up: [`docs/PORTFOLIO.md`](docs/PORTFOLIO.md). Decisions: [`docs/DECISIONS.md`](docs/DECISIONS.md).

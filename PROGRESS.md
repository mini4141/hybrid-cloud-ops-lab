# Progress

Cloud window start: 2026-12-19T14:40:05Z (first resource created). Hard limit 2 h.

Note: Phase 1 runs the Ansible roles against Docker containers (systemd as PID 1) as the hosts, with kind in place of
MicroShift and MinIO in place of S3. OpenStack, LXD and MicroShift run only in Phase 2 on the EC2 host.

## Phase 0: scaffold
- [x] Repo layout from SPECS §4, README, PROGRESS, DECISIONS, .gitignore, .gitattributes, .env.example, CI workflow

## Requirement coverage (SPECS §2)
- [x] Linux on high-load production hosts: Ansible base role, `tools/hostdiag.py`
- [x] Terraform modules, new and extended: `infra/modules/*`
- [ ] OpenStack as a consumer: VMs, networking, storage: `infra/modules/openstack-app`
- [ ] OKD or Kubernetes workloads: MicroShift, kind locally
- [x] Helm and Helmfile: `deploy/helmfile.yaml.gotmpl`
- [x] Ansible: `ansible/roles/*`
- [x] GitLab CI/CD: `.gitlab-ci.yml`
- [ ] AWS EC2, VPC, S3, RDS, ALB, IAM: `infra/modules/aws-*`
- [ ] Virtual machines and bare metal: LXD system containers and VMs
- [x] Prometheus, VictoriaMetrics, Grafana: `observability/`
- [x] ELK: Elasticsearch, Logstash, Kibana, Filebeat
- [x] Linux internals: cgroups, namespaces, storage, tuning: `tools/hostdiag.py`, sysctl in base role
- [x] Multi-region infrastructure as code (Terragrunt): `infra/live/ap-southeast-2`, `ap-southeast-1`
- [x] PostgreSQL and Redis-compatible caches (Valkey): Ansible roles
- [ ] Container runtimes (containerd, LXD): `docs/runtimes.md`
- [x] Data storage engines: SQL, NoSQL, object storage: PostgreSQL, Valkey, MinIO
- [x] Backup, DR and business continuity: pgBackRest, MinIO mirror, drill
- [x] SLOs and SLAs for data platforms: `slo/*.yaml`, report
- [x] Automation in storage CI/CD: GitLab CI jobs for Ansible and Terraform

## Phase 1: local
Done 2026-12-19: 10/10 test layers, GitHub Actions green, DR drill RPO 4.0 s / RTO 198.9 s (objectives 30 s / 600 s).
- [x] `tests/`: pytest, ansible-check, helmfile-lint
- [x] `logs/`: ansible-run, helmfile-diff, gitlab-ci-local, dr-drill (local), hostdiag, data-stores, slo-report.md
- [x] `screenshots/01-grafana-fleet.png`, `02-kibana.png`, `03-grafana-dr-drill.png`, `04-ci.png`
- [x] `scripts/test-all.sh` green, CI green on `main`

## Phase 2: cloud (AWS)
- [ ] `screenshots/01-cloud-grafana-fleet.png`, `02-cloud-kibana.png`
- [ ] `logs/openstack-resources.txt`, `logs/lxc-list.txt`, `logs/microshift-pods.txt`, `logs/cloud-dr-drill.txt`, `resources.txt`

## Phase 3: destroy
- [ ] `destroy.sh` (OpenStack first, buckets emptied, `terragrunt run --all destroy`), `verify-destroyed.sh` exit 0

## Phase 4: write-up
- [ ] `docs/PORTFOLIO.md`

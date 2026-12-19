# Progress

Cloud window: not started.

Note: Phase 1 runs the Ansible roles against Docker containers (systemd as PID 1) as the hosts, with kind in place of
MicroShift and MinIO in place of S3. OpenStack, LXD and MicroShift run only in Phase 2 on the EC2 host.

## Phase 0: scaffold
- [x] Repo layout from SPECS §4, README, PROGRESS, DECISIONS, .gitignore, .gitattributes, .env.example, CI workflow

## Requirement coverage (SPECS §2)
- [ ] Linux on high-load production hosts: Ansible base role, `tools/hostdiag.py`
- [ ] Terraform modules, new and extended: `infra/modules/*`
- [ ] OpenStack as a consumer: VMs, networking, storage: `infra/modules/openstack-app`
- [ ] OKD or Kubernetes workloads: MicroShift, kind locally
- [ ] Helm and Helmfile: `deploy/helmfile.yaml.gotmpl`
- [ ] Ansible: `ansible/roles/*`
- [ ] GitLab CI/CD: `.gitlab-ci.yml`
- [ ] AWS EC2, VPC, S3, RDS, ALB, IAM: `infra/modules/aws-*`
- [ ] Virtual machines and bare metal: LXD system containers and VMs
- [ ] Prometheus, VictoriaMetrics, Grafana: `observability/`
- [ ] ELK: Elasticsearch, Logstash, Kibana, Filebeat
- [ ] Linux internals: cgroups, namespaces, storage, tuning: `tools/hostdiag.py`, sysctl in base role
- [ ] Multi-region infrastructure as code (Terragrunt): `infra/live/ap-southeast-2`, `ap-southeast-1`
- [ ] PostgreSQL and Redis-compatible caches (Valkey): Ansible roles
- [ ] Container runtimes (containerd, LXD): `docs/runtimes.md`
- [ ] Data storage engines: SQL, NoSQL, object storage: PostgreSQL, Valkey, MinIO
- [ ] Backup, DR and business continuity: pgBackRest, MinIO mirror, drill
- [ ] SLOs and SLAs for data platforms: `slo/*.yaml`, report
- [ ] Automation in storage CI/CD: GitLab CI jobs for Ansible and Terraform

## Phase 1: local
- [ ] `tests/`: pytest, ansible-check, helmfile-lint
- [ ] `logs/`: ansible-run, helmfile-diff, gitlab-ci-local, dr-drill (local), hostdiag, data-stores, slo-report.md
- [ ] `screenshots/01-grafana-fleet.png`, `02-kibana.png`, `03-grafana-dr-drill.png`, `04-ci.png`
- [ ] `scripts/test-all.sh` green, CI green on `main`

## Phase 2: cloud (AWS)
- [ ] `screenshots/01-cloud-grafana-fleet.png`, `02-cloud-kibana.png`
- [ ] `logs/openstack-resources.txt`, `logs/lxc-list.txt`, `logs/microshift-pods.txt`, `logs/cloud-dr-drill.txt`, `resources.txt`

## Phase 3: destroy
- [ ] `destroy.sh` (OpenStack first, buckets emptied, `terragrunt run --all destroy`), `verify-destroyed.sh` exit 0

## Phase 4: write-up
- [ ] `docs/PORTFOLIO.md`

# Progress

Cloud window: 2026-12-19T14:40:05Z (first resource created) to 16:30:56Z (destroy complete), 1 h 51 min.

Note: Phase 1 runs the Ansible roles against Docker containers (systemd as PID 1) as the hosts, with kind in place of
MicroShift and MinIO in place of S3. OpenStack, LXD and MicroShift run only in Phase 2 on the EC2 host.

## Phase 0: scaffold
- [x] Repo layout from SPECS §4, README, PROGRESS, DECISIONS, .gitignore, .gitattributes, .env.example, CI workflow

## Requirement coverage (SPECS §2)
- [x] Linux on high-load production hosts: Ansible base role, `tools/hostdiag.py`
- [x] Terraform modules, new and extended: `infra/modules/*`
- [ ] OpenStack as a consumer: VMs, networking, storage: `infra/modules/openstack-app` (module validated; not applied: Sunbeam did not come up in the window)
- [x] OKD or Kubernetes workloads: MicroShift, kind locally
- [x] Helm and Helmfile: `deploy/helmfile.yaml.gotmpl`
- [x] Ansible: `ansible/roles/*`
- [x] GitLab CI/CD: `.gitlab-ci.yml`
- [x] AWS EC2, VPC, S3, RDS, ALB, IAM: `infra/modules/aws-*`
- [x] Virtual machines and bare metal: LXD system containers and VMs
- [x] Prometheus, VictoriaMetrics, Grafana: `observability/`
- [x] ELK: Elasticsearch, Logstash, Kibana, Filebeat
- [x] Linux internals: cgroups, namespaces, storage, tuning: `tools/hostdiag.py`, sysctl in base role
- [x] Multi-region infrastructure as code (Terragrunt): `infra/live/ap-southeast-2`, `ap-southeast-1`
- [x] PostgreSQL and Redis-compatible caches (Valkey): Ansible roles
- [x] Container runtimes (containerd, LXD): `docs/runtimes.md`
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
Partial. Missing: OpenStack (Sunbeam bootstrap failed twice: first on LXD bridge/storage conflicts, then on a non-pristine MicroCeph disk; the retry did not finish before the window closed), the ap-southeast-1 region (denied by the account SCP; DR bucket and witness ran in ap-southeast-2), the DR witness CloudWatch output and the MinIO-to-S3 mirror listing (not captured).
- [x] `screenshots/01-cloud-grafana-fleet.png`, `02-cloud-kibana.png` (plus 03 DR drill, 04 sample service)
- [x] `logs/lxc-list.txt`, `logs/microshift-pods.txt`, `logs/cloud-dr-drill.txt` (RPO 9.0 s, RTO 97.3 s), `resources.txt`, smoke 12/12
- [ ] `logs/openstack-resources.txt`: no OpenStack resources (Sunbeam not ready); the file records why

## Phase 3: destroy
- [x] `destroy.sh` (host first, buckets emptied, `terragrunt run --all destroy`), `verify-destroyed.sh` exit 0. A quoting bug made the final `run --all destroy` a no-op on the first run; it was run again by hand and the script fixed.

## Phase 4: write-up
- [ ] `docs/PORTFOLIO.md`

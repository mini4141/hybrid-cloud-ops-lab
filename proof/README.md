# Proof index

Each artifact on one line, with what it proves.

## Phase 1: local (Docker hosts, kind, MinIO, Compose observability)

Fleet hosts are Docker containers with systemd as PID 1; kind stands in for MicroShift and MinIO for S3. OpenStack, LXD and MicroShift run only in Phase 2.

### Tests
- [tests/summary.txt](phase1-local/tests/summary.txt): all 10 layers of `scripts/test-all.sh` pass (gitlab-ci-local re-run on its own after a `.gitlab-ci.yml` fix).
- [tests/pytest.xml](phase1-local/tests/pytest.xml): pytest for `hostdiag` parsing and the SLO report (JUnit XML).
- [tests/terraform-validate.txt](phase1-local/tests/terraform-validate.txt): `terraform fmt -check`, `terraform validate` for the 5 modules, `terragrunt hcl fmt --check`.
- [tests/terragrunt-plan.txt](phase1-local/tests/terragrunt-plan.txt): offline `terragrunt run --all plan`: 7 units, both regions (no credentials, no API calls).
- [tests/ansible-syntax-lint.txt](phase1-local/tests/ansible-syntax-lint.txt): syntax check and ansible-lint at the `production` profile.
- [tests/ansible-check.txt](phase1-local/tests/ansible-check.txt): check mode against the running hosts reports no changes.
- [tests/ansible-idempotence.txt](phase1-local/tests/ansible-idempotence.txt): second apply run, `changed=0` on all 4 hosts (F2).
- [tests/helmfile-lint.txt](phase1-local/tests/helmfile-lint.txt), [tests/helmfile-diff.txt](phase1-local/tests/helmfile-diff.txt): `helmfile lint`, and `helmfile diff` after sync shows no affected releases.

### Logs
- [logs/terragrunt-plan.txt](phase1-local/logs/terragrunt-plan.txt): full plan output: resources in ap-southeast-2 and ap-southeast-1 from one module set (F1).
- [logs/ansible-run.txt](phase1-local/logs/ansible-run.txt): first Ansible run building the fleet (base hardening, node_exporter, Filebeat, MinIO, PostgreSQL + pgBackRest, Valkey).
- [logs/helmfile-diff.txt](phase1-local/logs/helmfile-diff.txt): diff before the first sync (everything new) and after it (no changes) (F3).
- [logs/kind-pods.txt](phase1-local/logs/kind-pods.txt): sample service and exporters running on kind; the service counts visits in Valkey.
- [logs/gitlab-ci-local.txt](phase1-local/logs/gitlab-ci-local.txt): GitLab pipeline run with gitlab-ci-local: lint, plan, ansible-check, helmfile-diff pass; apply is manual.
- [logs/dr-drill.txt](phase1-local/logs/dr-drill.txt), [logs/dr-drill.json](phase1-local/logs/dr-drill.json): headline drill: primary host destroyed, rebuilt by Ansible, restored by pgBackRest from MinIO, replica reseeded (F5).
- [logs/slo-report.md](phase1-local/logs/slo-report.md): RPO 4.0 s (objective 30 s) and RTO 198.9 s (objective 600 s): PASS.
- [logs/hostdiag.txt](phase1-local/logs/hostdiag.txt): `hostdiag` on a unit capped at 0.2 CPU: throttled in almost every period, own net and mnt namespaces; Valkey unthrottled (F6).
- [logs/data-stores.txt](phase1-local/logs/data-stores.txt): PostgreSQL 16 version, heartbeat rows, streaming replica, timeline after drills, pgBackRest info (repo1 + repo2), Valkey keys, MinIO buckets, Valkey snapshots and their mirror.
- [logs/observability.txt](phase1-local/logs/observability.txt): every VictoriaMetrics target up; Elasticsearch log counts by host and level (F4).

### Screenshots
- [01-grafana-fleet.png](phase1-local/screenshots/01-grafana-fleet.png): fleet dashboard: targets up, host metrics, PostgreSQL commits, replication lag (the spike is the drill), Valkey, MinIO, sample service.
- [02-kibana.png](phase1-local/screenshots/02-kibana.png): saved search "Fleet errors" over Filebeat -> Logstash -> Elasticsearch. The errors are real: MinIO drive timeouts while the laptop ran the CI pipeline.
- [03-grafana-dr-drill.png](phase1-local/screenshots/03-grafana-dr-drill.png): DR dashboard during the drill: heartbeat failing, drill phases, `pg_up`, recovery.
- [04-ci.png](phase1-local/screenshots/04-ci.png): GitHub Actions mirror of the pipeline.

## Phase 2: AWS (ap-southeast-2)

Cloud window 2026-12-19 14:40:05Z to 16:30:56Z (1 h 51 min). **Partial:** OpenStack (Sunbeam) did not finish bootstrapping in the window, so no OpenStack network, server or volume was created; the ap-southeast-1 units could not be applied (the account's service control policy denies that region), so the DR copy used a second bucket in ap-southeast-2.

### Tests
- [tests/cloud-smoke.txt](phase2-cloud/tests/cloud-smoke.txt): 12/12 checks pass: sample service through the ALB (counter in Valkey), Grafana and Kibana through the ALB (operator IP only), every VictoriaMetrics target up, fleet logs in Elasticsearch, streaming replica, pgBackRest backups in both repositories, Valkey, MicroShift node Ready, OpenShift Route, RDS over TLS.
- [tests/ansible-check-cloud.txt](phase2-cloud/tests/ansible-check-cloud.txt): check mode against the LXD fleet: `changed=0` on every host; one MinIO task fails in check mode only (a command that is skipped in check mode feeds the next task).

### Logs
- [logs/apply-infra.txt](phase2-cloud/logs/apply-infra.txt), [logs/apply-host.txt](phase2-cloud/logs/apply-host.txt): Terragrunt applies (ap-southeast-1 refused by the SCP in the first run, kept as evidence).
- [logs/terragrunt-plan.txt](phase2-cloud/logs/terragrunt-plan.txt): plan after apply: no changes for network, buckets, RDS and witness; the host shows 2 in-place changes; ap-southeast-1 units plan but are not applied.
- [logs/lxc-list.txt](phase2-cloud/logs/lxc-list.txt): the LXD fleet (system containers pg-primary, pg-replica, valkey, minio, obs) and the `microshift` virtual machine on the EC2 host; Sunbeam's Juju controller also runs there.
- [logs/ansible-run.txt](phase2-cloud/logs/ansible-run.txt): the same roles as Phase 1 over `community.general.lxd`; first full backups go to both S3 buckets with the instance role.
- [logs/microshift-pods.txt](phase2-cloud/logs/microshift-pods.txt): MicroShift 4.19 (OKD, CentOS Stream 9, CRI-O) Ready; sample service, PostgreSQL/Valkey/RDS exporters running; the OpenShift Route answers through the router.
- [logs/helmfile.txt](phase2-cloud/logs/helmfile.txt), [logs/helmfile-diff.txt](phase2-cloud/logs/helmfile-diff.txt): Helmfile sync on MicroShift. `helmfile diff` failed on the host: helm-diff 3.13.1 passes flags Helm 4.3 rejects (works locally with the helmfile image).
- [logs/cloud-dr-drill.txt](phase2-cloud/logs/cloud-dr-drill.txt), [logs/cloud-dr-drill.json](phase2-cloud/logs/cloud-dr-drill.json), [logs/cloud-slo-report.md](phase2-cloud/logs/cloud-slo-report.md): the headline drill in AWS: LXD container `pg-primary` deleted, relaunched, rebuilt by Ansible, restored by pgBackRest from S3; **RPO 9.0 s (objective 30 s), RTO 97.3 s (objective 600 s): PASS**; replica reseeded and streaming.
- [logs/hostdiag.txt](phase2-cloud/logs/hostdiag.txt): `hostdiag` inside the LXD container: 0.2-CPU unit throttled in 100 of 101 periods.
- [logs/data-stores.txt](phase2-cloud/logs/data-stores.txt): PostgreSQL 16 heartbeat rows and timeline, pgBackRest repo1 and repo2, Valkey 8.1.4 (`sample:hits` 846), MinIO buckets and Valkey snapshots, RDS PostgreSQL 16.13 over TLS. The MinIO-to-S3 mirror listing came back empty and was not verified.
- [logs/openstack-resources.txt](phase2-cloud/logs/openstack-resources.txt): why there is no OpenStack proof: Sunbeam's state at the end of the window.
- [resources.txt](phase2-cloud/resources.txt): EC2 (m8i.4xlarge with nested virtualisation, t3.small witness), EBS, ALB with healthy targets, RDS db.t4g.micro single-AZ private, both buckets. The DR witness log query failed (Git Bash path conversion), so its CloudWatch output is not shown.

### Screenshots
- [01-cloud-grafana-fleet.png](phase2-cloud/screenshots/01-cloud-grafana-fleet.png): 10 targets up (including the RDS exporter), fleet metrics, MinIO objects growing with snapshots, steady sample-service traffic.
- [02-cloud-kibana.png](phase2-cloud/screenshots/02-cloud-kibana.png): "Fleet errors" saved search over the LXD fleet's logs.
- [03-cloud-grafana-dr-drill.png](phase2-cloud/screenshots/03-cloud-grafana-dr-drill.png): the AWS drill: heartbeat lost at 15:38:33Z, back at 15:40:10Z.
- [04-cloud-sample-service.png](phase2-cloud/screenshots/04-cloud-sample-service.png): the sample service through the public ALB.

## Phase 3: destroy
- [phase3-destroy/verify-destroyed.txt](phase3-destroy/verify-destroyed.txt): `verify-destroyed.sh` exit 0: no instance, volume, ALB, RDS instance, NAT gateway or bucket left; remaining tagging-API hits are stale index entries confirmed gone by direct calls.

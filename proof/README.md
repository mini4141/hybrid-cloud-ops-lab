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

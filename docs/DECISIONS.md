# Decisions

One line per decision: date, decision, reason.

- 2026-12-19: Terragrunt v1.2.4 is downloaded into `.local/bin`; Helmfile v1.9.0 (with helm and helm-diff) runs from `ghcr.io/helmfile/helmfile`; Ansible runs from a project image (`ansible/Dockerfile`, ansible-core 2.21.7, which supports Python 3.12); gitlab-ci-local 4.78.0 runs through `npx` with a repo-local npm cache. Nothing installed with winget. Reason: keep the host unchanged.
- 2026-12-19: Terragrunt 1.x replaced `run-all` with `run --all`; scripts use `terragrunt run --all plan|apply|destroy`. Reason: the old command no longer exists in the pinned version.
- 2026-12-19: The Terragrunt root file is `infra/live/root.hcl` (not `terragrunt.hcl`). Reason: Terragrunt advises against a root `terragrunt.hcl` with `run --all`.
- 2026-12-19: `TG_OFFLINE=true` generates an AWS provider with placeholder keys and skipped account/credential checks, a fixed AMI id and dependency mocks, so `terragrunt run --all plan` runs locally and in CI with no cloud calls. Reason: Phase 1 makes no cloud calls and CI holds no credentials.
- 2026-12-19: MinIO comes from the PGSTY build (`minio_20260804...amd64.deb`, the last MinIO-named release of the maintained fork). Reason: upstream MinIO is archived and `dl.min.io` answers 410 for community binaries.
- 2026-12-19: The MinIO bucket mirror and the Valkey snapshot upload use rclone (Ubuntu package). Reason: the MinIO client is gone with the upstream binaries, and rclone reads both MinIO and S3 (with the EC2 instance role through `env_auth`).
- 2026-12-19: Local fleet hosts are Ubuntu 24.04 containers with systemd as PID 1 (`fleet/Dockerfile`), configured over the Docker connection. Reason: the same roles (apt, systemd units, users) then run unchanged on LXD guests in AWS.
- 2026-12-19: In containers the base role keeps chrony and auditd installed but stopped (`base_chrony_enabled`/`base_auditd_enabled: false`), and only network-namespaced sysctls are set. Reason: a container cannot own the clock or the audit subsystem, and non-namespaced sysctls would change the shared kernel.
- 2026-12-19: pgBackRest uses two repositories: repo1 local to the site, repo2 the cross-region copy (two MinIO buckets locally; S3 in ap-southeast-2 and ap-southeast-1 in AWS). Reason: one tool covers both the backup and the cross-region copy.
- 2026-12-19: MinIO serves TLS with a self-signed certificate and clients skip verification. Reason: pgBackRest talks to S3 over TLS only; a lab CA is not worth the extra moving part.
- 2026-12-19: The PostgreSQL role decides by itself: a fresh primary with backups in the repository restores (delta restore, WAL replay to the end of the archive); with none it creates the stanza and takes the first full backup. Reason: the same playbook builds the fleet and rebuilds a lost host in the DR drill.
- 2026-12-19: The sample service is a standard-library Python app mounted from a ConfigMap into the official `python:3.12.12-slim` image. Reason: no image registry is needed on kind or MicroShift.
- 2026-12-19: The heartbeat writer pushes `hcol_heartbeat_ok` and `hcol_heartbeat_last_id` to VictoriaMetrics' import API. Reason: the DR dashboard shows the outage and recovery without a custom exporter.

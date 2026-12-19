# AI usage

The code, configuration and documents in this repository were written with an AI coding assistant (Claude Code)
working from `SPECS.md` and `CLAUDE.md`. Review and verification:

- Every layer was run, not only written: `scripts/test-all.sh` (pytest, Terraform validate, offline Terragrunt plan,
  Ansible syntax/lint, check mode and idempotence against running hosts, Helmfile lint and diff, the GitLab pipeline
  through gitlab-ci-local, and the DR drill) and the GitHub Actions mirror.
- Behaviour was checked against live systems: replication state, pgBackRest `info`, VictoriaMetrics targets,
  Elasticsearch document counts, and the measured drill numbers in `proof/`.
- Failures found while running were fixed in code and recorded in `docs/DECISIONS.md` or `PROGRESS.md`.

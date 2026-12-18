# CLAUDE.md — hybrid-cloud-ops-lab

These are the engineering rules for Claude Code on this repository. You work **fully autonomously**. Don't stop to ask the user questions. When something is ambiguous, pick the simplest option that keeps every stack item in §2 covered. Record it in `docs/DECISIONS.md` (one line: date, decision, reason) and keep going. Read `SPECS.md` end to end before writing any code. It is the source of truth for features, architecture and proof.

## 1. Project at a glance

| | |
|---|---|
| Project | Hybrid Cloud Ops Lab: a hybrid private-cloud operations lab: OpenStack, OKD-derived MicroShift and LXD workloads beside AWS, managed with Terraform and Terragrunt, Ansible, Helmfile and GitLab CI, observed with VictoriaMetrics, Grafana and ELK, with a backup and disaster-recovery drill for PostgreSQL, Valkey and MinIO |
| Repo | public GitHub repo `hybrid-cloud-ops-lab`. `origin` is already configured and the default branch is `main` |
| Target role | DevOps engineer for high-load hybrid platforms (Linux, Terraform, OpenStack as a consumer, OKD or Kubernetes, Helm and Helmfile, Ansible, GitLab CI, AWS, virtual machines and bare metal, Prometheus, VictoriaMetrics, Grafana, ELK), SRE for public cloud (Linux internals, multi-region Terraform with Terragrunt, PostgreSQL, Valkey, containerd and LXD, Grafana), and platform engineer for data storage (SQL, NoSQL and object storage automation, backup and DR, SLOs) |
| Pitch | Real estates mix private clouds, bare metal and AWS, and the data stores on them must survive a bad day. Terragrunt drives Terraform for AWS in two regions and for an OpenStack cloud, Ansible configures a fleet of LXD machines that run PostgreSQL, Valkey and MinIO, Helmfile deploys workloads to MicroShift, and VictoriaMetrics and ELK watch it all. The one provable behaviour is a disaster-recovery drill that destroys the primary database host and restores it from backup within the stated RPO and RTO. |
| Cloud | AWS |
| Priority | **Breadth of the tech stack beats depth of business logic.** Every technology in §2 must appear in running code and be visible in the proof. Full validation, edge cases and complete domain rules are out of scope. |

## 2. Mandatory tech stack

| Area | Technology |
|---|---|
| Languages | Python 3.12 (ops tooling, checks), Bash, HCL, YAML |
| Linux | Ubuntu 24.04: systemd, cgroups v2 and namespaces diagnostics script, LXD system containers and VMs as the bare-metal fleet stand-in, containerd |
| Private cloud | OpenStack single node (MicroStack or Sunbeam) consumed through the Terraform OpenStack provider: network, server, volume |
| Kubernetes | MicroShift (OKD-derived single-node OpenShift) in the cloud, kind locally; Helm charts deployed with Helmfile |
| IaC | Terraform with Terragrunt (live configs for ap-southeast-2 and ap-southeast-1), AWS EC2, VPC, ALB, S3, RDS, IAM |
| Config management | Ansible roles: base hardening, postgresql, valkey, minio, filebeat, node exporter |
| CI | GitLab CI (`.gitlab-ci.yml`, run with gitlab-ci-local) and a GitHub Actions mirror |
| Data stores | PostgreSQL 16 with pgBackRest, Valkey 8, MinIO (object storage) |
| Observability | VictoriaMetrics with Prometheus exporters, Grafana, ELK (Elasticsearch, Logstash, Kibana) with Filebeat |
| Reliability | SLO file per data store, backup and restore drill with RPO and RTO, runbooks |
| Cloud services | EC2, VPC, ALB, S3, RDS PostgreSQL, IAM, CloudWatch Logs |
| Docs | Markdown, Mermaid |

Don't swap an item for an alternative. If a library is unavailable or broken, use the closest equivalent and log the swap in `docs/DECISIONS.md`.

## 3. Environment

- The host is a **Windows 11 PC**. Claude Code's shell is Git Bash, and the container runtime is Docker Desktop (WSL2 backend). Write automation as POSIX `bash` scripts under `scripts/` and use forward-slash paths. Add a `.gitattributes` with `* text=auto eol=lf` so scripts keep LF line endings.
- Prerequisites: Python 3.12, Terraform, Terragrunt, Ansible (in a container), Helm, Helmfile, kubectl, kind, gitlab-ci-local (npm), Docker Desktop, AWS CLI v2. If one is missing, install it with `winget` or the official installer and record the version in `docs/DECISIONS.md`.
- The `gh` CLI is logged in to the owner's GitHub account. The AWS CLI v2 and Azure CLI are installed.
- Don't use Bitnami charts or images (their free catalogue has been retired). Use official upstream images and charts.

## 4. Cloud account rules

- Profile: **`deployer`** (shared by all projects; isolate by `hybrid-cloud-ops-lab` in names and tags, and destroy only resources tagged or named for this project). Always pass it explicitly, either as `--profile deployer` or by exporting `AWS_PROFILE=deployer` inside the scripts. Never use the default profile or any other profile.
- Region: **`ap-southeast-2`** for everything except global services such as CloudFront and IAM.
- The profile has `PowerUserAccess` + `IAMFullAccess`. Start Phase 2 with `aws sts get-caller-identity --profile deployer`. If that fails, stop and write the reason at the top of `PROGRESS.md`.
- Tag every resource with `Project=hybrid-cloud-ops-lab`, `Ephemeral=true`, `ManagedBy=<tool>` and `Owner=alvieirvansyah`.
- Use AWS only. Where a requirement names another hyperscaler, use the equivalent stated in `SPECS.md`.
- IaC: Terraform (`infra/`). Don't create resources by hand in the console: every cloud resource comes from code in `infra/`. Keep IaC state local and gitignored.
- Deployment runs **from this PC via scripts** (`scripts/deploy.sh`, `scripts/destroy.sh`). GitHub Actions only builds and tests, and never holds cloud credentials.

## 5. Phases and gates

Work strictly in order. A phase is done only when its proof exists (§8) and its items are ticked in `PROGRESS.md`. Commit and push at the end of every phase.

1. **Phase 0, scaffold.** Set up the repo layout from `SPECS.md` §4. Create `README.md`, `PROGRESS.md` (copy every checklist item from `SPECS.md` §2 and §9–§11 into it), `docs/DECISIONS.md`, `.gitignore`, `.gitattributes`, `.env.example` and the CI workflow.
2. **Phase 1, local.** Build every feature in `SPECS.md` §5. Everything runs on this PC with Docker and local tooling, and makes **no cloud calls**: use the local stand-ins listed in `SPECS.md`. Run the full test suite, then capture proof into `proof/phase1-local/`. Phase 1 counts as "ready for next" only when `scripts/test-all.sh` is green, the CI run on `main` is green, and the proof index is complete.
3. **Phase 2, cloud showcase.** Deploy with `scripts/deploy.sh`, run the smoke/e2e tests against the cloud endpoints and capture proof into `proof/phase2-cloud/`. Keep the stack alive only as long as capturing takes, with a target of **under 2 hours**.
4. **Phase 3, destroy.** Right after capturing, run `scripts/destroy.sh` and then `scripts/verify-destroyed.sh`, and save the output to `proof/phase3-destroy/`. This phase is **mandatory even if Phase 2 partly failed**. Never end a session with cloud resources running.
5. **Phase 4, write-up.** Write `docs/PORTFOLIO.md`. It needs the problem, an architecture diagram (Mermaid), a stack → requirement table, the key screenshots (relative links into `proof/`), what was hard, the approximate cloud cost and how to reproduce. This file becomes a technical page on alvieirvansyah.com.

## 6. Engineering rules

- Keep it simple and conventional: idiomatic layout for each language, small modules, no premature abstraction, no dead code.
- Configure through environment variables, with a committed `.env.example`. Real `.env` files are gitignored.
- **Never commit secrets.** That includes credentials, IaC state, `.terraform/`, `cdk.out/`, kubeconfigs, private keys and certificates. Generate local dev keys and certs into a gitignored `.local/` folder.
- Every HTTP service exposes a health endpoint (`/healthz` or the framework idiom) and logs structured JSON to stdout.
- Pin versions: commit lockfiles and pin container images to at least a minor tag.
- Use one command for each job:
  - `scripts/dev-up.sh` starts everything locally and `scripts/dev-down.sh` stops it.
  - `scripts/seed.sh` loads demo data. Start-up may run it automatically so that demos never start empty.
  - `scripts/test-all.sh` runs every test layer.
  - `scripts/capture-proof.sh <phase>` captures the proof for a phase.
- Keep `README.md` current. It covers what the project is, the architecture diagram, a quickstart, deploy/destroy, a link to `proof/README.md` and `docs/PORTFOLIO.md`, and the CI badge.
- Leave the machine as you found it: when the work ends, remove this project's containers, volumes, images, kind clusters, build output and the cache growth, as in `guide/OPERATIONS-GUIDE.md` ("Disk stays the same"). Keep source, `proof/` and `docs/`.
- Don't put any hiring company's name anywhere in the repo. Describe the target role generically.
- `docs/AI_USAGE.md`: briefly note how AI coding tools were used and how their output was reviewed and tested.

## 7. Testing rules

- Tests are **shallow by design**: one happy-path test per feature or flow is enough. Don't write exhaustive validation or edge-case tests.
- Required layers: Ansible molecule-style runs against Docker containers locally (check mode and apply), `terraform validate` and `terragrunt run-all plan` for both regions, Helmfile lint and diff, pytest for the Python ops tools, a GitLab CI pipeline run with gitlab-ci-local, and the headline DR drill with measured RPO and RTO.
- `scripts/test-all.sh` runs every local layer and exits non-zero on failure. CI runs every layer that doesn't need the cloud.
- Save test output as files (JUnit XML, an HTML report or a plain log) under the current phase's `proof/.../tests/`.

## 8. Proof rules

Proof is the deliverable. Use this folder layout:

```
proof/
  README.md                 # index: each artifact on one line, with what it proves
  phase1-local/
    screenshots/            # PNG, named NN-what-it-shows.png
    logs/                   # captured service logs and CLI output
    tests/                  # test reports
  phase2-cloud/
    screenshots/  logs/  tests/
    resources.txt           # deployed cloud resources (from IaC outputs / describe calls)
  phase3-destroy/
    verify-destroyed.txt
```

- Capture screenshots with a script (`scripts/capture-proof.sh`, driving Playwright headless), never by hand, so they can be reproduced. The screenshots listed in `SPECS.md` are the minimum.
- There is no cloud console login, so render cloud-side visuals from the CLI (metric graph images where the CLI offers them, otherwise `describe`/`list` output saved as logs).
- Before saving logs or CLI output, redact account/subscription/project IDs, access keys, tokens, passwords and the deployer's public IP.
- Proof must show the system **working**, with real data flowing through it, and not just "deployed".

## 9. Cost and safety guardrails

- Use the smallest viable sizes: one m6i.xlarge EC2 host (OpenStack single node, LXD and MicroShift) and one t3.small in the second region, both in public subnets with no NAT; RDS PostgreSQL db.t4g.micro single AZ; one S3 bucket per region for backups; one ALB.
- **No NAT gateways or firewall appliances.** Also no HA or multi-zone databases, provisioned IOPS, reserved capacity, domains, or Marketplace subscriptions.
- Databases: delete protection off, skip the final snapshot, minimal backup retention. Buckets and registries are force-destroyable. Log retention 1 day, created by IaC so it is destroyed with it.
- Public app endpoints are fine for the showcase. Keep databases private. Don't open SSH or database ports to the internet and don't use SSH at all.
- Don't send real emails or SMS, and don't call paid third-party APIs. Anything external is mocked unless `SPECS.md` says otherwise.
- `scripts/destroy.sh` must be idempotent and safe to re-run. It first removes anything that would block the destroy (run `terragrunt run-all destroy` for both regions, delete OpenStack resources first through Terraform, empty the S3 buckets).
- `scripts/verify-destroyed.sh` lists anything still tagged Project=hybrid-cloud-ops-lab through the tagging API and runs the specific checks in `SPECS.md` §11. It exits non-zero if anything billable remains. Tag/label indexes can lag by minutes, so confirm each hit with a direct describe call before failing.

## 10. Git and CI

- Use Conventional Commits (`feat:`, `fix:`, `test:`, `docs:`, `infra:`, `chore:`). Commit small and often, and push to `origin main` at least at the end of every phase.
- `.github/workflows/ci.yml` runs build, lint and the cloud-free tests on every push and pull request. Keep it green.
- Never force-push `main`. Never commit build output, dependency folders (`node_modules`, `target`, `bin`, `obj`, `.venv`) or state files.

## 11. Project-specific rules

- Headline DR drill: write a heartbeat row every second, destroy the LXD container that runs the PostgreSQL primary, rebuild it with Ansible and restore with pgBackRest from S3; report RPO (last heartbeat lost) and RTO (time to first successful write) against the SLO file.
- Phase 1 runs the Ansible roles against Docker containers as the hosts; OpenStack, LXD and MicroShift run only in Phase 2 on the EC2 host. Say so in `PROGRESS.md` and the portfolio.
- OpenStack is used as a consumer: Terraform creates a network, a CirrOS server and a volume through the OpenStack API. If instances cannot boot without nested virtualisation, keep the network and volume and log it.
- Terragrunt keeps one module set and two region folders; a `run-all plan` shows both regions. Only the second region's S3 bucket and one small instance are real; everything else lives in the first region.
- Linux internals: `tools/hostdiag.py` prints cgroup v2 limits and namespaces for a running service and is shown against a throttled container.
- The m6i.xlarge host is the biggest cost; start it last and destroy it first.

## 12. Definition of done

- [ ] Every stack item in §2 is used in running code. Cross-check with the coverage matrix in `SPECS.md` §2 and tick each row in `PROGRESS.md`.
- [ ] Phase 1 proof is complete, and all tests are green locally and in CI.
- [ ] Phase 2 proof is complete: cloud screenshots, a cloud test run and the resource list.
- [ ] Phase 3: everything is destroyed and `verify-destroyed.txt` shows nothing billable left.
- [ ] `docs/PORTFOLIO.md` and `README.md` are written, and everything is committed and pushed.

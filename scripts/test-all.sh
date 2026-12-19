#!/usr/bin/env bash
# Every local test layer. --ci runs only the layers that need neither the running lab nor the cloud.
# Reports go to .local/reports/; a summary line per layer goes to .local/reports/summary.txt.
. "$(dirname "$0")/env.sh"
cd "$ROOT"
CI_ONLY=0; [ "${1:-}" = "--ci" ] && CI_ONLY=1
R="$LOCAL/reports"; : > "$R/summary.txt"
FAIL=0
layer() {  # layer <name> <command...>
  local name="$1"; shift
  log "layer: $name"
  if "$@" > "$R/$name.txt" 2>&1; then echo "PASS $name" | tee -a "$R/summary.txt"
  else echo "FAIL $name (see .local/reports/$name.txt)" | tee -a "$R/summary.txt"; tail -30 "$R/$name.txt"; FAIL=1; fi
}

py() {
  if [ "$CI_ONLY" = 1 ]; then
    pip install -q "psycopg[binary]==3.3.10" "pyyaml==6.0.5" "pytest==9.2.0" "ruff==0.17.8" && ruff check tools tests && pytest -q --junitxml="$R/pytest.xml"
  else
    uv run --python 3.12 ruff check tools tests && uv run --python 3.12 pytest -q --junitxml="$(winpath "$R/pytest.xml")"
  fi
}
tf_validate() {
  terraform fmt -check -recursive infra/modules || return 1
  for m in infra/modules/*/; do
    echo "== $m"; (cd "$m" && terraform init -backend=false -input=false >/dev/null && terraform validate) || return 1
  done
  terragrunt hcl fmt --check --working-dir infra/live
}
tg_plan() {
  [ "$CI_ONLY" = 1 ] && [ ! -x "$(command -v terragrunt)" ] && {
    curl -fsSL -o "$LOCAL/bin/terragrunt" "https://github.com/gruntwork-io/terragrunt/releases/download/$TERRAGRUNT_VERSION/terragrunt_linux_amd64" && chmod +x "$LOCAL/bin/terragrunt"; }
  (cd infra/live && env -u AWS_PROFILE TG_OFFLINE=true terragrunt run --all --provider-cache --queue-exclude-dir openstack/app --non-interactive -- plan -lock=false -no-color) | tee "$R/terragrunt-plan-full.txt" | grep -E "Plan:|\] terraform:   # " || return 1
  [ "$(grep -c 'Plan:' "$R/terragrunt-plan-full.txt")" -eq 7 ]
}
ansible_syntax() {
  docker build -q -t hcol-ansible:1 ansible >/dev/null
  MSYS_NO_PATHCONV=1 docker run --rm -v "$(winpath "$ROOT/ansible"):/work" hcol-ansible:1 sh -c \
    'ansible-playbook -i inventories/local site.yml --syntax-check -e @ci-vars.yml && ansible-lint --offline -p site.yml roles/'
}
ansible_check() {   # check mode against the running containers: must report no changes on a configured fleet
  bash scripts/ansible.sh ansible-playbook -i inventories/local site.yml --check | tee /dev/stderr | grep -E "^(pg-|valkey|minio)" | tee "$R/ansible-check-recap.txt"
  ! grep -E "changed=[1-9]|failed=[1-9]|unreachable=[1-9]" "$R/ansible-check-recap.txt"
}
ansible_idempotence() {  # a second apply run reports zero changes
  bash scripts/ansible.sh ansible-playbook -i inventories/local site.yml | grep -A8 "PLAY RECAP" | tee "$R/ansible-idempotence-recap.txt"
  ! grep -E "changed=[1-9]|failed=[1-9]|unreachable=[1-9]" "$R/ansible-idempotence-recap.txt"
}
helmfile_lint() {
  MSYS_NO_PATHCONV=1 docker run --rm -v "$(winpath "$ROOT/deploy"):/wd" -w /wd "$HELMFILE_IMAGE" sh -c 'helmfile -e local lint && helmfile -e local template | grep -c "^kind:"'
}
helmfile_diff() { SKIP_SECRET=1 bash scripts/helmfile.sh local diff --detailed-exitcode --context 2; }
gitlab_ci() {
  bash scripts/gitlab-ci.sh
}
dr_drill() { bash scripts/dr-drill.sh; }

layer pytest py
layer terraform-validate tf_validate
layer terragrunt-plan tg_plan
layer ansible-syntax-lint ansible_syntax
layer helmfile-lint helmfile_lint
if [ "$CI_ONLY" = 0 ]; then
  layer ansible-check ansible_check
  layer ansible-idempotence ansible_idempotence
  layer helmfile-diff helmfile_diff
  layer gitlab-ci-local gitlab_ci
  [ "${SKIP_DRILL:-0}" = 1 ] || layer dr-drill dr_drill
fi
cat "$R/summary.txt"
exit $FAIL

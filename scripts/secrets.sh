#!/usr/bin/env bash
# Generate local passwords once into .local/ (gitignored): JSON for Ansible, env for scripts.
. "$(dirname "$0")/env.sh"
[ -f "$LOCAL/secrets.json" ] && exit 0
gen() { python -c "import secrets;print(secrets.token_urlsafe(18))"; }
cat > "$LOCAL/secrets.json" <<JSON
{"minio_root_password": "$(gen)", "pg_postgres_password": "$(gen)", "pg_replicator_password": "$(gen)",
 "pg_exporter_password": "$(gen)", "pg_app_password": "$(gen)", "valkey_password": "$(gen)", "grafana_admin_password": "$(gen)"}
JSON
python - "$LOCAL/secrets.json" > "$LOCAL/secrets.env" <<'PY'
import json, sys
for k, v in json.load(open(sys.argv[1])).items():
    print(f"{k.upper()}={v}")
PY
log "secrets written to .local/"

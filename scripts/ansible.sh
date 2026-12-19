#!/usr/bin/env bash
# Run ansible-playbook (or another ansible command) from the project's control-node image.
# Usage: scripts/ansible.sh ansible-playbook -i inventories/local site.yml [args]
. "$(dirname "$0")/env.sh"
MSYS_NO_PATHCONV=1 docker run --rm --network "$NETWORK" \
  -e ANSIBLE_CONFIG=/repo/ansible/ansible.cfg -e ANSIBLE_FORCE_COLOR="${ANSIBLE_FORCE_COLOR:-0}" \
  -v /var/run/docker.sock:/var/run/docker.sock \
  -v "$(winpath "$ROOT"):/repo" -v "$(winpath "$LOCAL"):/local" -w /repo/ansible \
  hcol-ansible:1 "$@"

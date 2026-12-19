#!/usr/bin/env bash
# Run the GitLab pipeline locally with gitlab-ci-local (in a container: it needs rsync and a Linux shell).
. "$(dirname "$0")/env.sh"
docker build -q -t hcol-gitlab-ci-local:1 -f "$ROOT/ci/gitlab-ci-local.Dockerfile" "$ROOT/ci" >/dev/null
MSYS_NO_PATHCONV=1 docker run --rm -v /var/run/docker.sock:/var/run/docker.sock \
  -v "$(winpath "$ROOT"):/repo" hcol-gitlab-ci-local:1 --no-color --variable TG_OFFLINE=true "$@"

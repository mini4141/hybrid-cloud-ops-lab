# Ansible control node in a container: ansible-core with the docker, general and posix collections and the docker CLI.
FROM python:3.12-slim
ARG DOCKER_VERSION=29.10.2
RUN apt-get update && apt-get install -y --no-install-recommends curl ca-certificates openssh-client && rm -rf /var/lib/apt/lists/* \
 && curl -fsSL https://download.docker.com/linux/static/stable/x86_64/docker-${DOCKER_VERSION}.tgz | tar -xz -C /usr/local/bin --strip-components=1 docker/docker \
 && pip install --no-cache-dir "ansible-core==2.21.7" "ansible-lint==26.11.1" \
 && ansible-galaxy collection install community.docker:==5.4.2 community.general:==14.1.0 ansible.posix:==2.2.2 -p /usr/share/ansible/collections
WORKDIR /work

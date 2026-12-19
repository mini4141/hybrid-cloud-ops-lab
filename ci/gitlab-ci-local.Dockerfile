# gitlab-ci-local runner image: Node, git, rsync and the docker CLI (jobs run as sibling containers).
FROM node:24-slim
ARG DOCKER_VERSION=29.10.2
RUN apt-get update && apt-get install -y --no-install-recommends git rsync curl ca-certificates && rm -rf /var/lib/apt/lists/* \
 && curl -fsSL https://download.docker.com/linux/static/stable/x86_64/docker-${DOCKER_VERSION}.tgz | tar -xz -C /usr/local/bin --strip-components=1 docker/docker \
 && npm install -g gitlab-ci-local@4.78.0 && npm cache clean --force
RUN git config --global --add safe.directory '*'
WORKDIR /repo
ENTRYPOINT ["gitlab-ci-local"]

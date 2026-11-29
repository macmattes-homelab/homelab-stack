#!/bin/sh
# Bootstrap auf Hosts ohne bash (z. B. Alpine): führt scripts/bootstrap.sh in
# einem wegwerfbaren docker:cli-Container aus.
#
# Voraussetzungen: Docker + Docker-Socket. Es werden KEINE Pakete auf dem Host
# installiert. Das Repo wird unter demselben absoluten Pfad gemountet, damit
# relative Bind-Mounts im Compose-File auf dem Host gültig sind.
#
#   ./scripts/bootstrap-docker.sh [--skip-init] [--with-apps]
set -eu
cd "$(dirname "$0")/.."
PWD_ABS="$(pwd)"

exec docker run --rm --network host \
  -v "${PWD_ABS}:${PWD_ABS}" \
  -w "${PWD_ABS}" \
  -v /var/run/docker.sock:/var/run/docker.sock \
  docker:29-cli \
  sh -c 'apk add --no-cache bash curl openssl python3 docker-cli-compose >/dev/null 2>&1; exec bash scripts/bootstrap.sh "$@"' sh "$@"

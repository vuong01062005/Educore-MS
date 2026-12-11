#!/bin/bash
# Build (va tuy chon push) 4 image microservice.
#   bash build.sh            # chi build
#   bash build.sh push       # build + push (can: docker login, repo public)
# Doi namespace/tag:  REGISTRY=tenban TAG=2.1 bash build.sh push
set -eo pipefail
cd "$(dirname "$0")"
REGISTRY=${REGISTRY:-madlwavre}
TAG=${TAG:-2.0}
SERVICES="auth account course enrollment"
DOCKER="docker"; docker info >/dev/null 2>&1 || DOCKER="sudo docker"

for s in $SERVICES; do
  echo "== build educore-$s:$TAG"
  $DOCKER build --build-arg SERVICE=$s -t $REGISTRY/educore-$s:$TAG .
done

if [ "$1" = push ]; then
  for s in $SERVICES; do
    echo "== push educore-$s:$TAG"
    $DOCKER push $REGISTRY/educore-$s:$TAG
  done
  echo "Xong. Nho dat 4 repo o Docker Hub o che do Public de cac VM pull duoc."
fi

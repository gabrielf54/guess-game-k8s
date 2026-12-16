#!/bin/sh
# Constrói e publica as imagens no Docker Hub para amd64 e arm64.
# Uso: docker login && sh scripts/publicar-imagens.sh <usuario-docker-hub> [versao]
set -e
USUARIO="${1:?informe o usuário do Docker Hub}"
VERSAO="${2:-1.0.0}"
cd "$(dirname "$0")/.."

docker buildx inspect guess-game-builder >/dev/null 2>&1 \
  || docker buildx create --name guess-game-builder --driver docker-container >/dev/null

docker buildx build --builder guess-game-builder --platform linux/amd64,linux/arm64 \
  -f Dockerfile -t "docker.io/$USUARIO/guess-game-backend:$VERSAO" --push .

docker buildx build --builder guess-game-builder --platform linux/amd64,linux/arm64 \
  -f frontend/Dockerfile --build-arg REACT_APP_BACKEND_URL=/api \
  -t "docker.io/$USUARIO/guess-game-frontend:$VERSAO" --push .

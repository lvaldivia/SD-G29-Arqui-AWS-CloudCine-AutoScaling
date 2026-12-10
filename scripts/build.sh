#!/bin/bash
# Construye la imagen Docker de CloudCine y la ejecuta en el puerto 80 de la instancia.
# Uso, desde la raíz del repo:  sudo ./scripts/build.sh [versión]     (por defecto v1)
# Se puede volver a ejecutar: reemplaza el contenedor anterior.
set -euo pipefail
cd "$(dirname "$0")/.."

VERSION="${1:-v1}"

docker build --build-arg APP_VERSION="$VERSION" -t "cloudcine:$VERSION" .

docker rm -f cloudcine >/dev/null 2>&1 || true
# Puerto 80 de la instancia -> 8080 del contenedor
docker run -d --name cloudcine --restart unless-stopped \
  -p 80:8080 \
  -e CHAOS_ENABLED="${CHAOS_ENABLED:-true}" \
  "cloudcine:$VERSION"

docker ps --filter name=cloudcine

#!/bin/bash
# Datos de usuario de cloudcine-web-lt: despliega el backend de CloudCine en esta instancia EC2.
#   1. instala Docker
#   2. extrae el código del backend (viene comprimido en base64 dentro de este script)
#   3. construye la imagen en la instancia y la ejecuta en el puerto 80
# Los valores __X__ los reemplaza scripts/lib.sh al crear la plantilla de lanzamiento.
# El progreso queda en /var/log/cloud-init-output.log y en EC2 > Instancia > Acciones >
# Monitorear y solucionar problemas > Obtener registro del sistema.
set -euxo pipefail

dnf install -y docker
systemctl enable --now docker

mkdir -p /opt/cloudcine
cd /opt/cloudcine
echo "__BUNDLE__" | base64 -d | tar -xz

docker build --build-arg APP_VERSION=__VERSION__ -t cloudcine:__VERSION__ .

# Puerto 80 de la instancia -> 8080 del contenedor.
# HttpPutResponseHopLimit=2 en la plantilla permite que el contenedor lea IMDSv2.
docker run -d --name cloudcine --restart unless-stopped \
  -p 80:8080 \
  -e CHAOS_ENABLED=__CHAOS__ \
  cloudcine:__VERSION__

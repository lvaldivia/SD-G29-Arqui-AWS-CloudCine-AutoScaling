#!/bin/bash
# Datos de usuario de cloudcine-web-lt (Parte 2 de la guía): despliega el backend desde GitHub.
dnf install -y docker git
systemctl enable --now docker
git clone https://github.com/lvaldivia/SD-G29-Arqui-AWS-CloudCine-AutoScaling.git /opt/cloudcine
cd /opt/cloudcine
docker build -t cloudcine .
docker run -d --name cloudcine --restart unless-stopped -p 80:8080 -e CHAOS_ENABLED=true cloudcine

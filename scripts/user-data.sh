#!/bin/bash
# Datos de usuario de la plantilla de lanzamiento: despliega CloudCine desde GitHub.
dnf install -y docker git
systemctl enable --now docker
git clone https://github.com/lvaldivia/SD-G29-Arqui-AWS-CloudCine-AutoScaling.git /opt/cloudcine
bash /opt/cloudcine/scripts/build.sh

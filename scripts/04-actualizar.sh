#!/usr/bin/env bash
# Paso opcional: publica una nueva versión del backend en las EC2 sin cortar el servicio.
#   1) crea una nueva versión de cloudcine-web-lt con el código actual incrustado
#   2) lanza un Instance Refresh: el ASG reemplaza las instancias de a una,
#      manteniendo al menos 50 % sanas detrás del ALB.
# Uso: edita el código en cloudcine/ y ejecuta  APP_VERSION=v2 ./04-actualizar.sh
source "$(dirname "$0")/lib.sh"
require aws tar base64

[ "$APP_VERSION" != "v1" ] || { warn "Indica una versión nueva: APP_VERSION=v2 ./04-actualizar.sh"; exit 1; }
asg_exists || { warn "No existe $ASG_NAME. Ejecuta ./01-desplegar.sh"; exit 1; }

VPC_ID="$(default_vpc)"
APP_SG_ID="$(sg_id "$APP_SG_NAME" "$VPC_ID")"

log "Nueva versión de $LT_NAME con el backend $APP_VERSION"
VER="$(awsq ec2 create-launch-template-version --launch-template-name "$LT_NAME" \
  --version-description "backend $APP_VERSION" --launch-template-data "$(launch_template_data "$APP_SG_ID")" \
  --query LaunchTemplateVersion.VersionNumber --output text)"
aws ec2 modify-launch-template --launch-template-name "$LT_NAME" --default-version "$VER" >/dev/null
ok "versión $VER por defecto"

log "Instance Refresh en $ASG_NAME"
REFRESH="$(awsq autoscaling start-instance-refresh --auto-scaling-group-name "$ASG_NAME" \
  --preferences '{"MinHealthyPercentage":50,"InstanceWarmup":300}' \
  --query InstanceRefreshId --output text)"
ok "iniciado ($REFRESH). Sigue el avance en la pestaña Actualización de instancias del ASG, o:"
echo "    aws autoscaling describe-instance-refreshes --auto-scaling-group-name $ASG_NAME --region $REGION"

#!/usr/bin/env bash
# Paso 1: despliega CloudCine en EC2 (Partes 1 a 4 de la guía).
#   cloudcine-alb-sg, cloudcine-app-sg, cloudcine-web-lt (EC2 con Docker + backend),
#   cloudcine-tg, cloudcine-alb (+ oyente HTTP 80) y cloudcine-asg.
# Se puede volver a ejecutar: lo que ya existe se reutiliza.
source "$(dirname "$0")/lib.sh"
require aws tar base64

# ------------------------------------------------------------------ red
log "VPC por defecto y subredes de $AZ1 / $AZ2"
VPC_ID="$(default_vpc)"
[ -n "$VPC_ID" ] || { warn "No hay VPC por defecto en $REGION"; exit 1; }
SUBNET1="$(default_subnet "$VPC_ID" "$AZ1")"
SUBNET2="$(default_subnet "$VPC_ID" "$AZ2")"
[ -n "$SUBNET1" ] && [ -n "$SUBNET2" ] || { warn "Faltan subredes por defecto en $AZ1/$AZ2"; exit 1; }
ok "$VPC_ID  |  $AZ1=$SUBNET1  $AZ2=$SUBNET2"

# ------------------------------------------------------------------ Parte 1: grupos de seguridad
ensure_sg() { # $1 nombre, $2 descripción
  local id
  id="$(sg_id "$1" "$VPC_ID")"
  if [ -z "$id" ]; then
    id="$(awsq ec2 create-security-group --group-name "$1" --description "$2" --vpc-id "$VPC_ID" \
      --tag-specifications "ResourceType=security-group,Tags=$TAGS_EC2" \
      --query GroupId --output text)"
  fi
  echo "$id"
}

log "Parte 1 - Grupos de seguridad"
ALB_SG_ID="$(ensure_sg "$ALB_SG_NAME" "HTTP desde internet hacia el ALB")"
APP_SG_ID="$(ensure_sg "$APP_SG_NAME" "HTTP solo desde el ALB")"

aws ec2 authorize-security-group-ingress --group-id "$ALB_SG_ID" \
  --protocol tcp --port 80 --cidr 0.0.0.0/0 >/dev/null 2>&1 || true
aws ec2 authorize-security-group-ingress --group-id "$APP_SG_ID" \
  --protocol tcp --port 80 --source-group "$ALB_SG_ID" >/dev/null 2>&1 || true
ok "$ALB_SG_NAME=$ALB_SG_ID (80 desde 0.0.0.0/0)"
ok "$APP_SG_NAME=$APP_SG_ID (80 solo desde $ALB_SG_NAME)"

# ------------------------------------------------------------------ Parte 2: plantilla de lanzamiento
log "Parte 2 - Plantilla de lanzamiento $LT_NAME (backend $APP_VERSION)"
LT_DATA="$(launch_template_data "$APP_SG_ID")"
if lt_exists; then
  VER="$(awsq ec2 create-launch-template-version --launch-template-name "$LT_NAME" \
    --version-description "backend $APP_VERSION" --launch-template-data "$LT_DATA" \
    --query LaunchTemplateVersion.VersionNumber --output text)"
  aws ec2 modify-launch-template --launch-template-name "$LT_NAME" --default-version "$VER" >/dev/null
  ok "nueva versión $VER (por defecto)"
else
  aws ec2 create-launch-template --launch-template-name "$LT_NAME" \
    --version-description "v1 pagina CloudCine (backend $APP_VERSION)" \
    --launch-template-data "$LT_DATA" \
    --tag-specifications "ResourceType=launch-template,Tags=$TAGS_EC2" >/dev/null
  ok "creada (versión 1)"
fi

# ------------------------------------------------------------------ Parte 3.1: grupo de destino
log "Parte 3.1 - Grupo de destino $TG_NAME"
TG_ARN="$(tg_arn)"
if [ -z "$TG_ARN" ]; then
  TG_ARN="$(awsq elbv2 create-target-group --name "$TG_NAME" \
    --protocol HTTP --port 80 --protocol-version HTTP1 --vpc-id "$VPC_ID" \
    --target-type instance --ip-address-type ipv4 \
    --health-check-protocol HTTP --health-check-path /salud/ \
    --tags "${TAGS_KV[@]}" \
    --query 'TargetGroups[0].TargetGroupArn' --output text)"
fi
ok "$TG_ARN"

# ------------------------------------------------------------------ Parte 3.2: ALB + oyente
log "Parte 3.2 - Application Load Balancer $ALB_NAME"
ALB_ARN="$(alb_arn)"
if [ -z "$ALB_ARN" ]; then
  ALB_ARN="$(awsq elbv2 create-load-balancer --name "$ALB_NAME" \
    --type application --scheme internet-facing --ip-address-type ipv4 \
    --subnets "$SUBNET1" "$SUBNET2" --security-groups "$ALB_SG_ID" \
    --tags "${TAGS_KV[@]}" \
    --query 'LoadBalancers[0].LoadBalancerArn' --output text)"
fi
LISTENER="$(awsq elbv2 describe-listeners --load-balancer-arn "$ALB_ARN" \
  --query 'Listeners[?Port==`80`].ListenerArn | [0]' --output text | none2empty)"
if [ -z "$LISTENER" ]; then
  aws elbv2 create-listener --load-balancer-arn "$ALB_ARN" --protocol HTTP --port 80 \
    --default-actions Type=forward,TargetGroupArn="$TG_ARN" >/dev/null
fi
log "Esperando a que el ALB esté Activo (2-5 min)"
aws elbv2 wait load-balancer-available --load-balancer-arns "$ALB_ARN"
ok "$(alb_dns)"

# ------------------------------------------------------------------ Parte 4: Auto Scaling Group
log "Parte 4 - Auto Scaling Group $ASG_NAME"
if asg_exists; then
  aws autoscaling update-auto-scaling-group --auto-scaling-group-name "$ASG_NAME" \
    --launch-template "LaunchTemplateName=$LT_NAME,Version=\$Default" \
    --min-size "$ASG_MIN" --desired-capacity "$ASG_DESIRED" --max-size "$ASG_MAX"
  ok "ya existía: actualizado (usa ./04-actualizar.sh para reemplazar las instancias)"
else
  aws autoscaling create-auto-scaling-group --auto-scaling-group-name "$ASG_NAME" \
    --launch-template "LaunchTemplateName=$LT_NAME,Version=\$Default" \
    --min-size "$ASG_MIN" --desired-capacity "$ASG_DESIRED" --max-size "$ASG_MAX" \
    --vpc-zone-identifier "$SUBNET1,$SUBNET2" \
    --target-group-arns "$TG_ARN" \
    --health-check-type ELB --health-check-grace-period 300 \
    --default-instance-warmup 300 \
    --tags "ResourceId=$ASG_NAME,ResourceType=auto-scaling-group,Key=Proyecto,Value=$TAG_PROYECTO,PropagateAtLaunch=true" \
           "ResourceId=$ASG_NAME,ResourceType=auto-scaling-group,Key=Clase,Value=$TAG_CLASE,PropagateAtLaunch=true" \
           "ResourceId=$ASG_NAME,ResourceType=auto-scaling-group,Key=Entorno,Value=$TAG_ENTORNO,PropagateAtLaunch=true"
  ok "creado (mín $ASG_MIN, deseada $ASG_DESIRED, máx $ASG_MAX, comprobación ELB)"
fi

aws autoscaling put-scaling-policy --auto-scaling-group-name "$ASG_NAME" \
  --policy-name "cpu-${CPU_TARGET}-target-tracking" --policy-type TargetTrackingScaling \
  --target-tracking-configuration "{\"PredefinedMetricSpecification\":{\"PredefinedMetricType\":\"ASGAverageCPUUtilization\"},\"TargetValue\":${CPU_TARGET}.0}" \
  >/dev/null
ok "política de seguimiento de destino: CPU $CPU_TARGET %"

# ------------------------------------------------------------------ resumen
DNS="$(alb_dns)"
cat <<EOF

  Listo. Las instancias tardan 4-6 min en quedar Healthy (instalan Docker y construyen el backend).

    Página:  http://$DNS/
    Salud:   http://$DNS/salud/
    API:     http://$DNS/api/info

  Siguiente: ./02-probar.sh
EOF

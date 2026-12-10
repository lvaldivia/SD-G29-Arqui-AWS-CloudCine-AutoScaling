#!/usr/bin/env bash
# Limpieza: borra todo en el orden de la guía (primero el ASG, si no vuelve a lanzar instancias).
# Uso: ./99-limpiar.sh
source "$(dirname "$0")/lib.sh"
require aws

echo "Se borrarán en $REGION: $ASG_NAME (y sus EC2), $ALB_NAME, $TG_NAME, $LT_NAME, $APP_SG_NAME, $ALB_SG_NAME."
read -r -p "Escribe 'borrar' para continuar: " R
[ "$R" = "borrar" ] || { echo "Cancelado."; exit 0; }

# 1. ASG
log "1. Auto Scaling Group $ASG_NAME"
if asg_exists; then
  aws autoscaling delete-auto-scaling-group --auto-scaling-group-name "$ASG_NAME" --force-delete
  printf '   esperando a que terminen sus instancias'
  while asg_exists; do printf '.'; sleep 10; done; echo
  ok "eliminado"
else ok "no existe"; fi

# 2. ALB
log "2. Balanceador $ALB_NAME"
ALB_ARN="$(alb_arn)"
if [ -n "$ALB_ARN" ]; then
  aws elbv2 delete-load-balancer --load-balancer-arn "$ALB_ARN"
  aws elbv2 wait load-balancers-deleted --load-balancer-arns "$ALB_ARN"
  ok "eliminado"
else ok "no existe"; fi

# 3. Grupo de destino
log "3. Grupo de destino $TG_NAME"
TG_ARN="$(tg_arn)"
if [ -n "$TG_ARN" ]; then aws elbv2 delete-target-group --target-group-arn "$TG_ARN"; ok "eliminado"
else ok "no existe"; fi

# 4. Plantilla de lanzamiento
log "4. Plantilla $LT_NAME"
if lt_exists; then aws ec2 delete-launch-template --launch-template-name "$LT_NAME" >/dev/null; ok "eliminada"
else ok "no existe"; fi

# 5. Grupos de seguridad (primero el de la app, que referencia al del ALB)
log "5. Grupos de seguridad"
VPC_ID="$(default_vpc)"
for NAME in "$APP_SG_NAME" "$ALB_SG_NAME"; do
  ID="$(sg_id "$NAME" "$VPC_ID")"
  [ -n "$ID" ] || { ok "$NAME no existe"; continue; }
  # Las interfaces de red del ALB tardan unos minutos en liberarse
  for i in $(seq 30); do
    if aws ec2 delete-security-group --group-id "$ID" 2>/dev/null; then ok "$NAME eliminado"; break; fi
    [ "$i" -eq 30 ] && warn "$NAME sigue en uso; reintenta en unos minutos"
    sleep 10
  done
done

log "Verificación: recursos con Proyecto=$TAG_PROYECTO que siguen en $REGION"
awsq resourcegroupstaggingapi get-resources --tag-filters Key=Proyecto,Values="$TAG_PROYECTO" \
  --query 'ResourceTagMappingList[].ResourceARN' --output text | tr '\t' '\n' | sed 's/^/   /'
echo "   (vacío = todo borrado; el Tag Editor puede tardar unos minutos en actualizarse)"

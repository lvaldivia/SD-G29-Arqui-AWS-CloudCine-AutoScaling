#!/usr/bin/env bash
# Paso 3: Parte 6 de la guía - simular una falla y ver la recuperación del ASG.
# Uso:
#   ./03-simular-falla.sh            termina una instancia (como si fallara el hardware)
#   ./03-simular-falla.sh app        la instancia sigue encendida, pero /salud/ responde 503
#                                    (requiere CHAOS_ENABLED=true; demuestra la comprobación ELB)
source "$(dirname "$0")/lib.sh"
require aws curl
MODO="${1:-instancia}"

DNS="$(alb_dns)"
TG_ARN="$(tg_arn)"
[ -n "$DNS" ] || { warn "No existe $ALB_NAME"; exit 1; }

if [ "$MODO" = "app" ]; then
  log "Rompiendo /salud/ en la instancia que atienda la solicitud"
  curl -s -X POST "http://$DNS/admin/romper"; echo
  ok "El grupo de destino la marcará Unhealthy tras 2 comprobaciones (~60 s) y el ASG la reemplazará."
else
  ID="$(awsq autoscaling describe-auto-scaling-groups --auto-scaling-group-names "$ASG_NAME" \
    --query 'AutoScalingGroups[0].Instances[?LifecycleState==`InService`] | [0].InstanceId' --output text | none2empty)"
  [ -n "$ID" ] || { warn "No hay instancias InService en $ASG_NAME"; exit 1; }
  log "Terminando $ID"
  aws ec2 terminate-instances --instance-ids "$ID" >/dev/null
  ok "terminada"
fi

log "Siguiendo la recuperación (Ctrl + C para salir)"
for i in $(seq 40); do
  echo
  echo "---- $(date +%H:%M:%S)  ALB -> $(curl -s -m 3 -H 'Connection: close' "http://$DNS/api/info" \
    | sed -E 's/.*"availability_zone": ?"([^"]+)".*"instance_id": ?"([^"]+)".*/\1 \2/')"
  awsq elbv2 describe-target-health --target-group-arn "$TG_ARN" \
    --query 'TargetHealthDescriptions[].[Target.Id,Target.AvailabilityZone,TargetHealth.State]' --output text \
    | sed 's/^/  destino  /'
  awsq autoscaling describe-scaling-activities --auto-scaling-group-name "$ASG_NAME" --max-items 2 \
    --query 'Activities[].[StatusCode,Description]' --output text | sed 's/^/  ASG      /'
  HEALTHY="$(awsq elbv2 describe-target-health --target-group-arn "$TG_ARN" \
    --query 'length(TargetHealthDescriptions[?TargetHealth.State==`healthy`])' --output text)"
  if [ "$i" -gt 3 ] && [ "$HEALTHY" -ge "$ASG_DESIRED" ]; then
    ok "Recuperado: $HEALTHY destinos healthy"
    exit 0
  fi
  sleep 15
done
warn "Aún no se recupera; revisa la pestaña Actividad del ASG."

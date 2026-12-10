#!/usr/bin/env bash
# Paso 2: pruebas de la Parte 5 de la guía.
#   - estado de los destinos de cloudcine-tg
#   - reparto entre zonas a través del ALB
#   - /salud/ responde OK
#   - la IP pública de una instancia NO responde (cloudcine-app-sg)
# Uso: ./02-probar.sh [número de solicitudes, por defecto 10]
source "$(dirname "$0")/lib.sh"
require aws curl
N="${1:-10}"

DNS="$(alb_dns)"
[ -n "$DNS" ] || { warn "No existe $ALB_NAME. Ejecuta ./01-desplegar.sh"; exit 1; }
TG_ARN="$(tg_arn)"

log "Destinos de $TG_NAME"
awsq elbv2 describe-target-health --target-group-arn "$TG_ARN" \
  --query 'TargetHealthDescriptions[].[Target.Id,Target.AvailabilityZone,TargetHealth.State,TargetHealth.Reason]' \
  --output table

HEALTHY="$(awsq elbv2 describe-target-health --target-group-arn "$TG_ARN" \
  --query 'length(TargetHealthDescriptions[?TargetHealth.State==`healthy`])' --output text)"
if [ "$HEALTHY" -lt 1 ]; then
  warn "Todavía no hay destinos healthy. Espera 3-5 min y vuelve a ejecutar."
  exit 1
fi

log "$N solicitudes a http://$DNS/api/info"
for _ in $(seq "$N"); do
  # -H 'Connection: close' fuerza una conexión nueva, como Ctrl + F5
  curl -s -H 'Connection: close' "http://$DNS/api/info" \
    | sed -E 's/.*"availability_zone": ?"([^"]+)".*"instance_id": ?"([^"]+)".*/  \1  \2/'
  echo
done | sed '/^$/d' | sort | uniq -c

log "http://$DNS/salud/"
printf '  %s\n' "$(curl -s -o /dev/null -w '%{http_code}' "http://$DNS/salud/") $(curl -s "http://$DNS/salud/")"

log "Acceso directo a la IP pública de una instancia (debe dar timeout)"
IP="$(awsq ec2 describe-instances \
  --filters Name=tag:aws:autoscaling:groupName,Values="$ASG_NAME" Name=instance-state-name,Values=running \
  --query 'Reservations[0].Instances[0].PublicIpAddress' --output text | none2empty)"
if [ -z "$IP" ]; then
  warn "no encontré instancias con IP pública"
elif curl -s -m 5 -o /dev/null "http://$IP/"; then
  warn "http://$IP/ RESPONDIÓ: revisa que $APP_SG_NAME solo acepte tráfico de $ALB_SG_NAME"
else
  ok "http://$IP/ no responde (timeout): solo el ALB puede llegar a las instancias"
fi

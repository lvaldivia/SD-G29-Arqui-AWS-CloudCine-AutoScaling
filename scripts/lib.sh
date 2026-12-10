# Funciones comunes. Se carga desde cada script: source "$(dirname "$0")/lib.sh"
set -euo pipefail

SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
PROJECT_DIR="$(cd "$SCRIPT_DIR/.." && pwd)"
# shellcheck source=config.sh
source "$SCRIPT_DIR/config.sh"

# Git Bash en Windows convierte argumentos como /salud/ en rutas C:/...; esto lo evita.
export MSYS_NO_PATHCONV=1
export MSYS2_ARG_CONV_EXCL="*"
export AWS_DEFAULT_REGION="$REGION"
export AWS_PAGER=""

log()  { printf '\033[1;33m==>\033[0m %s\n' "$*"; }
ok()   { printf '\033[1;32m  ✓\033[0m %s\n' "$*"; }
warn() { printf '\033[1;31m  !\033[0m %s\n' "$*"; }

# aws con salida de texto limpia (aws.exe en Windows agrega \r al final de línea).
awsq() { aws "$@" | tr -d '\r'; }

# Normaliza "None" (valor vacío de --output text) a cadena vacía.
none2empty() { local v; v="$(cat)"; [ "$v" = "None" ] && v=""; printf '%s' "$v"; }

require() {
  for c in "$@"; do
    command -v "$c" >/dev/null 2>&1 || { warn "Falta el comando '$c'"; exit 1; }
  done
}

# Formatos de etiqueta que pide cada servicio
TAGS_EC2="[{Key=Proyecto,Value=$TAG_PROYECTO},{Key=Clase,Value=$TAG_CLASE},{Key=Entorno,Value=$TAG_ENTORNO}]"
TAGS_KV=(Key=Proyecto,Value=$TAG_PROYECTO Key=Clase,Value=$TAG_CLASE Key=Entorno,Value=$TAG_ENTORNO)
TAGS_JSON="[{\"Key\":\"Proyecto\",\"Value\":\"$TAG_PROYECTO\"},{\"Key\":\"Clase\",\"Value\":\"$TAG_CLASE\"},{\"Key\":\"Entorno\",\"Value\":\"$TAG_ENTORNO\"}]"

default_vpc() {
  awsq ec2 describe-vpcs --filters Name=is-default,Values=true \
    --query 'Vpcs[0].VpcId' --output text | none2empty
}

default_subnet() { # $1 = vpc, $2 = az
  awsq ec2 describe-subnets \
    --filters Name=vpc-id,Values="$1" Name=availability-zone,Values="$2" Name=default-for-az,Values=true \
    --query 'Subnets[0].SubnetId' --output text | none2empty
}

sg_id() { # $1 = nombre, $2 = vpc
  awsq ec2 describe-security-groups \
    --filters Name=group-name,Values="$1" Name=vpc-id,Values="$2" \
    --query 'SecurityGroups[0].GroupId' --output text 2>/dev/null | none2empty
}

tg_arn() {
  awsq elbv2 describe-target-groups --names "$TG_NAME" \
    --query 'TargetGroups[0].TargetGroupArn' --output text 2>/dev/null | none2empty || true
}

alb_arn() {
  awsq elbv2 describe-load-balancers --names "$ALB_NAME" \
    --query 'LoadBalancers[0].LoadBalancerArn' --output text 2>/dev/null | none2empty || true
}

alb_dns() {
  awsq elbv2 describe-load-balancers --names "$ALB_NAME" \
    --query 'LoadBalancers[0].DNSName' --output text 2>/dev/null | none2empty || true
}

asg_exists() {
  [ -n "$(awsq autoscaling describe-auto-scaling-groups --auto-scaling-group-names "$ASG_NAME" \
    --query 'AutoScalingGroups[0].AutoScalingGroupName' --output text | none2empty)" ]
}

lt_exists() {
  aws ec2 describe-launch-templates --launch-template-names "$LT_NAME" >/dev/null 2>&1
}

# Comprime el código del backend (lo que necesita docker build) en base64.
code_bundle_b64() {
  tar -czf - -C "$PROJECT_DIR" --exclude=__pycache__ \
    Dockerfile requirements.txt gunicorn.conf.py cloudcine | base64 | tr -d '\n'
}

# Datos de usuario (texto plano) a partir de user-data.sh.tpl, con el código incrustado.
user_data() {
  sed -e "s|__BUNDLE__|$(code_bundle_b64)|" \
      -e "s|__CHAOS__|$CHAOS_ENABLED|g" \
      -e "s|__VERSION__|$APP_VERSION|g" \
      "$SCRIPT_DIR/user-data.sh.tpl"
}

user_data_b64() {
  local ud
  ud="$(user_data)"
  # Límite de EC2: 16 KB de datos de usuario antes de codificar.
  if [ "${#ud}" -gt 16384 ]; then
    warn "Los datos de usuario ocupan ${#ud} bytes (máximo 16384)"; return 1
  fi
  printf '%s\n' "$ud" | base64 | tr -d '\n'
}

# JSON de LaunchTemplateData: misma configuración que la Parte 2 de la guía; solo cambian
# los datos de usuario (Docker + backend) y el hop limit de IMDS (para el contenedor).
launch_template_data() { # $1 = id del SG de la app
  local ami
  ami="$(awsq ssm get-parameter --name /aws/service/ami-amazon-linux-latest/al2023-ami-kernel-default-x86_64 \
    --query Parameter.Value --output text)"
  cat <<EOF
{
  "ImageId": "$ami",
  "InstanceType": "$INSTANCE_TYPE",
  "SecurityGroupIds": ["$1"],
  "MetadataOptions": {"HttpTokens": "required", "HttpEndpoint": "enabled", "HttpPutResponseHopLimit": 2},
  "UserData": "$(user_data_b64)",
  "TagSpecifications": [
    {"ResourceType": "instance", "Tags": $TAGS_JSON},
    {"ResourceType": "volume",   "Tags": $TAGS_JSON}
  ]
}
EOF
}

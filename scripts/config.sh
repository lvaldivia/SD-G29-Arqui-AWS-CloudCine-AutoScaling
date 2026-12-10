# Configuración compartida por todos los scripts. Se carga con: source config.sh
# Los nombres son los mismos de la guía de la Actividad 4.

REGION="${AWS_REGION:-us-east-1}"
AZ1="${REGION}a"
AZ2="${REGION}b"

# Versión del backend: se muestra en la página y etiqueta la imagen Docker en cada EC2
APP_VERSION="${APP_VERSION:-v1}"

# Recursos (nombres de la guía)
ALB_SG_NAME="cloudcine-alb-sg"
APP_SG_NAME="cloudcine-app-sg"
LT_NAME="cloudcine-web-lt"
TG_NAME="cloudcine-tg"
ALB_NAME="cloudcine-alb"
ASG_NAME="cloudcine-asg"

INSTANCE_TYPE="t3.micro"
ASG_MIN=2
ASG_DESIRED=2
ASG_MAX=4
CPU_TARGET=50

# true habilita POST /admin/romper y /admin/reparar (demostración de la Parte 6).
# Esas rutas no tienen autenticación: úsalo solo en el laboratorio.
CHAOS_ENABLED="${CHAOS_ENABLED:-true}"

# Etiquetas
TAG_PROYECTO="cloudcine"
TAG_CLASE="5"
TAG_ENTORNO="dev"

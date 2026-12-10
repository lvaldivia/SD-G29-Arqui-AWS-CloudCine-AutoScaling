#!/usr/bin/env bash
# Genera user-data.txt: los datos de usuario con el backend incrustado, listos para pegar
# en la consola (Parte 2 de la guía, paso 10) si prefieres crear los recursos a mano.
# En ese caso, en Detalles avanzados de la plantilla pon además
# "Límite de saltos de respuesta de metadatos" = 2 (el contenedor lo necesita para leer IMDSv2).
# Uso: ./00-generar-user-data.sh
source "$(dirname "$0")/lib.sh"
require tar base64

OUT="$PROJECT_DIR/user-data.txt"
user_data > "$OUT"
ok "Generado $OUT ($(wc -c < "$OUT") bytes de 16384 permitidos)"

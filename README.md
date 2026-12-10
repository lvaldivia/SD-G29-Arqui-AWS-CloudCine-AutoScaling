# CloudCine: backend para la Actividad 4 (ALB + Auto Scaling)

Backend en Python (Flask + gunicorn) empaquetado en Docker. Reemplaza la página estática de Apache
de la guía *Actividad 04 - CloudCine detrás de un balanceador* y corre en las instancias EC2 del ASG. Los scripts despliegan la misma
arquitectura con AWS CLI y los mismos nombres de la guía.

```
Usuario ─► cloudcine-alb (HTTP 80, us-east-1a / us-east-1b) ─► cloudcine-tg ─► EC2 (Docker) en 1a | EC2 (Docker) en 1b
                                                                               └──────── cloudcine-asg ────────┘
```

## Inicio rápido (AWS CloudShell, sin instalar nada)

1. Entra a la consola de AWS con tu usuario administrador, en la región **us-east-1**.
2. Abre **CloudShell** (ícono `>_` arriba a la derecha).
3. Ejecuta:

```bash
git clone https://github.com/lvaldivia/SD-G29-Arqui-AWS-CloudCine-AutoScaling.git
cd SD-G29-Arqui-AWS-CloudCine-AutoScaling/scripts
./01-desplegar.sh      # crea todo y muestra el DNS del ALB (5-8 min)
./02-probar.sh         # espera 4-6 min a que las EC2 queden Healthy
./99-limpiar.sh        # al terminar: borra todo (el ALB cobra aunque no tenga tráfico)
```

CloudShell ya trae AWS CLI, git, tar, base64 y curl, y usa las credenciales de tu sesión.
Desde tu PC también funciona, pero necesitas AWS CLI configurada (`aws configure`) y Git Bash en Windows.

### Desde una instancia EC2 (alternativa)

1. Instala git: `sudo dnf install -y git` (Amazon Linux 2023 ya trae AWS CLI).
2. Asigna a la instancia un rol IAM con permisos sobre EC2, Elastic Load Balancing, Auto Scaling, SSM
   (lectura de parámetros) y Resource Groups Tagging (para el laboratorio basta `AdministratorAccess`):
   **EC2 → instancia → Acciones → Seguridad → Modificar rol de IAM**. No uses `aws configure` con tus claves en la instancia.
3. Clona y ejecuta los mismos comandos de arriba.
4. Al terminar, `99-limpiar.sh` no borra esa instancia ni su rol: elimínalos a mano.

## Rutas

| Ruta | Respuesta |
|---|---|
| `GET /` | Página de CloudCine con la instancia, la zona, el tipo, la IP privada y la cartelera |
| `GET /salud/` | `OK` (200). Es la comprobación de estado de `cloudcine-tg` |
| `GET /api/info` | Metadatos de la instancia en JSON (se leen con IMDSv2) |
| `GET /api/peliculas`, `/api/peliculas/<id>` | Cartelera en JSON |
| `POST /admin/romper` / `POST /admin/reparar` | Hacen que `/salud/` responda 503 o vuelva a 200. Solo funcionan con `CHAOS_ENABLED=true` |

Todas las respuestas llevan las cabeceras `X-CloudCine-Instance` y `X-CloudCine-AZ`.

## Estructura

```
cloudcine/            código Flask (metadatos IMDSv2, cartelera, plantilla HTML)
tests/                pruebas con pytest
Dockerfile            imagen python:3.12-slim, usuario sin privilegios, HEALTHCHECK
docker-compose.yml    simulación local: nginx (en el papel del ALB) + 2 "instancias"
scripts/              despliegue en EC2 (bash + AWS CLI)
```

## 1. Probar en tu PC

```bash
docker compose up --build
# http://localhost:8080  → alterna entre i-local-1a y i-local-1b
```

Pruebas:

```bash
docker run --rm -v "$PWD:/src" -w /src python:3.12-slim \
  sh -c "pip install -q -r requirements-dev.txt && pytest -q"
```

## 2. Desplegar en EC2

El backend corre **en las instancias EC2 del Auto Scaling Group**. No hace falta un registro de imágenes:
los datos de usuario de `cloudcine-web-lt` llevan el código comprimido. Cada EC2, al arrancar:

1. instala Docker (`dnf install -y docker`);
2. extrae el código en `/opt/cloudcine`;
3. construye la imagen ahí mismo (`docker build`);
4. ejecuta el contenedor con `-p 80:8080` y `--restart unless-stopped`.

Los recursos son exactamente los de la guía: 2 grupos de seguridad, plantilla de lanzamiento,
grupo de destino, ALB y ASG. No se crean roles IAM ni repositorios.

### Opción A: con scripts (AWS CLI)

**Requisitos:** AWS CLI configurada con tu usuario administrador (`aws configure`) y una terminal bash:
**Git Bash** en Windows, macOS/Linux o **AWS CloudShell** (sube la carpeta como .zip). Docker local **no**
hace falta. Si en la Actividad 3 dejaste una instancia encendida, termínala antes.

```bash
cd scripts
./01-desplegar.sh            # Partes 1-4: grupos de seguridad, plantilla, grupo de destino, ALB y ASG
./02-probar.sh               # Parte 5: destinos healthy, reparto entre zonas y timeout por IP pública
./03-simular-falla.sh        # Parte 6: termina una instancia y sigue la recuperación
./03-simular-falla.sh app    # variante: la EC2 sigue encendida, pero /salud/ da 503 y el ASG la reemplaza
APP_VERSION=v2 ./04-actualizar.sh   # opcional: despliega cambios del código sin cortar el servicio
./99-limpiar.sh              # borra todo en el orden de la guía (pide escribir "borrar")
```

Todos los scripts se pueden volver a ejecutar sin problema. Para cambiar la región, los nombres o el tamaño
del ASG, edita `scripts/config.sh`.

### Opción B: con la consola, siguiendo la guía

En la **Parte 2 (plantilla de lanzamiento)** de la guía:

- **Detalles avanzados → Límite de saltos de respuesta de metadatos: `2`.** Sin esto, el contenedor no puede leer
  IMDSv2 y la página muestra el ID del contenedor en vez de `i-...`.
- **Datos de usuario:** pega [`scripts/user-data-github.sh`](scripts/user-data-github.sh). La instancia instala Docker y git,
  clona este repositorio, construye la imagen y la ejecuta en el puerto 80.

**Puertos:** el contenedor escucha en el 8080, pero se publica en el **80** de la instancia (`-p 80:8080`).
Los grupos de seguridad, el grupo de destino y el ALB usan HTTP 80, igual que en la guía. No abras el 8080.

> Si cambias el código y no quieres subirlo a GitHub, `./scripts/00-generar-user-data.sh` crea `user-data.txt`
> con tu copia local incrustada; pégalo en lugar de `user-data-github.sh`.

### Qué cambia respecto a la guía

| Guía | Este backend |
|---|---|
| Apache sirve un HTML estático | Contenedor Docker con Flask + gunicorn en cada EC2 |
| Límite de saltos de metadatos por defecto | `HttpPutResponseHopLimit=2` (el contenedor está a un salto más de IMDS) |
| Instancias Healthy en 3-5 min | 4-6 min (además construye la imagen) |

Todo lo demás es igual a la guía: grupo de destino en `/salud/`, ALB, ASG (2/2/4, comprobación ELB, gracia de
300 s, CPU 50 %) y etiquetas `Proyecto=cloudcine`, `Clase=5` y `Entorno=dev`.

### Costo

Igual que la guía: menos de 0,15 USD por hora. **El ALB cobra aunque no tenga tráfico**: ejecuta
`./99-limpiar.sh` al terminar.

## Problemas frecuentes

| Problema | Solución |
|---|---|
| Los destinos quedan `unhealthy` más de 6 min | EC2 → instancia → **Acciones → Monitorear y solucionar problemas → Obtener registro del sistema**: ahí sale la salida del script de inicio. Busca el error de `dnf`, `docker build` o `docker run` |
| El ASG lanza y termina instancias sin parar | Igual que arriba. Si la construcción tarda más que el periodo de gracia, súbelo a 600 s |
| La página muestra un ID corto (del contenedor) en vez de `i-...` | La plantilla debe tener `HttpPutResponseHopLimit=2` |
| En Git Bash, la ruta de salud queda como `C:/Program Files/Git/salud/` | `lib.sh` exporta `MSYS_NO_PATHCONV=1`; ejecuta los scripts con `./` desde Git Bash |
| `/admin/romper` responde 404 | `CHAOS_ENABLED=false` en `config.sh`. Esa ruta no tiene autenticación: es solo para el laboratorio |

# CloudCine: backend para la Actividad 4 (ALB + Auto Scaling)

Backend en Python (Flask + gunicorn) empaquetado en Docker. Reemplaza la página estática de Apache
de la guía *Actividad 04 - CloudCine detrás de un balanceador* y corre en las instancias EC2 del ASG. Los scripts despliegan la misma
arquitectura con AWS CLI y los mismos nombres de la guía.

```
Usuario ─► cloudcine-alb (HTTP 80, us-east-1a / us-east-1b) ─► cloudcine-tg ─► EC2 (Docker) en 1a | EC2 (Docker) en 1b
                                                                               └──────── cloudcine-asg ────────┘
```

## Inicio rápido con scripts (AWS CloudShell, sin instalar nada)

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

## Laboratorio paso a paso (consola de AWS)

Son los mismos pasos de la guía *Actividad 4 · CloudCine detrás de un balanceador*.
Duración: 45–60 min · Costo: < 0,15 USD · Región: **us-east-1** · Red: **VPC por defecto**.

### Antes de empezar

- Inicia sesión con tu **usuario administrador**, no con el root.
- Verifica que la región sea **us-east-1 (Norte de Virginia)** y que tu presupuesto de 10 USD siga activo.
- Si en la Actividad 3 dejaste una instancia encendida, termínala: aquí el ASG crea las suyas.

### Lo que vas a crear

| Recurso | Valor |
|---|---|
| Grupos de seguridad | `cloudcine-alb-sg`: HTTP 80 desde 0.0.0.0/0 · `cloudcine-app-sg`: HTTP 80 solo desde `cloudcine-alb-sg` |
| Plantilla de lanzamiento | `cloudcine-web-lt` · Amazon Linux 2023 · t3.micro · `cloudcine-app-sg` · límite de saltos de metadatos 2 · datos de usuario de este repo |
| Grupo de destino | `cloudcine-tg` · instancias · HTTP 80 · comprobación de estado en `/salud/` |
| Balanceador | `cloudcine-alb` · ALB expuesto a internet · us-east-1a y us-east-1b |
| Auto Scaling Group | `cloudcine-asg` · mín. 2 · deseada 2 · máx. 4 · comprobación ELB · CPU objetivo 50 % |
| Etiquetas | `Proyecto=cloudcine` · `Clase=5` · `Entorno=dev` (en todos los recursos y en las instancias) |

### Parte 1 · Grupos de seguridad

**1.1 · cloudcine-alb-sg**

1. **EC2 → Grupos de seguridad → Crear grupo de seguridad**.
2. Nombre `cloudcine-alb-sg`, descripción `HTTP desde internet hacia el ALB`, VPC por defecto.
3. **Reglas de entrada → Agregar regla**: Tipo **HTTP**, Origen **Anywhere-IPv4** (`0.0.0.0/0`).
4. Deja las reglas de salida por defecto, agrega las etiquetas y haz clic en **Crear grupo de seguridad**.

**1.2 · cloudcine-app-sg**

1. **Crear grupo de seguridad**: nombre `cloudcine-app-sg`, descripción `HTTP solo desde el ALB`, VPC por defecto.
2. **Reglas de entrada → Agregar regla**: Tipo **HTTP**, Origen **Personalizada** → elige `cloudcine-alb-sg` (aparece como `sg-…`).
3. No agregues SSH. Agrega las etiquetas y haz clic en **Crear grupo de seguridad**.

> **Comprueba:** el origen de la regla de `cloudcine-app-sg` es un ID de grupo de seguridad (`sg-…`), no un rango de IP.

### Parte 2 · Plantilla de lanzamiento

1. **EC2 → Plantillas de lanzamiento → Crear plantilla de lanzamiento**.
2. Nombre `cloudcine-web-lt`, descripción de la versión `v1 pagina CloudCine`. Marca **Guía de Auto Scaling**.
3. AMI: **Amazon Linux 2023** (64 bits x86). Tipo de instancia: `t3.micro`.
4. Par de claves: **No incluir en la plantilla de lanzamiento**.
5. Configuración de red: Subred **No incluir en la plantilla**; Grupos de seguridad `cloudcine-app-sg`.
6. Etiquetas de recursos: `Proyecto=cloudcine`, `Clase=5`, `Entorno=dev` para **Instancias** y **Volúmenes**.
7. **Detalles avanzados**: Versión de metadatos **Solo V2 (token obligatorio)** y **Límite de saltos de respuesta de metadatos = `2`**.
8. **Datos de usuario**: pega [`scripts/user-data-github.sh`](scripts/user-data-github.sh):

   ```bash
   #!/bin/bash
   # Despliega el backend de CloudCine desde GitHub
   dnf install -y docker git
   systemctl enable --now docker
   git clone https://github.com/lvaldivia/SD-G29-Arqui-AWS-CloudCine-AutoScaling.git /opt/cloudcine
   cd /opt/cloudcine
   docker build -t cloudcine .
   docker run -d --name cloudcine --restart unless-stopped -p 80:8080 -e CHAOS_ENABLED=true cloudcine
   ```

9. Haz clic en **Crear plantilla de lanzamiento**.

> **Puertos:** la aplicación escucha en el 8080 dentro del contenedor y `-p 80:8080` la publica en el **puerto 80** de la
> instancia. Todo usa HTTP 80: **no abras el 8080**.
> **Límite de saltos = 2:** el contenedor está a un salto de red más que la instancia. Con el valor 1, IMDS no le responde.

### Parte 3 · Grupo de destino y balanceador

**3.1 · Grupo de destino cloudcine-tg**

1. **EC2 → Grupos de destino → Crear grupo de destino**. Tipo **Instancias**, nombre `cloudcine-tg`.
2. HTTP, puerto `80`, IPv4, VPC por defecto, versión de protocolo HTTP1.
3. Comprobaciones de estado: HTTP, ruta `/salud/`. Deja la configuración avanzada por defecto.
4. Agrega las etiquetas → **Siguiente**. **No registres instancias** (lo hará el ASG) → **Crear grupo de destino**.

| Comprobación de estado | Valor por defecto | Significa |
|---|---|---|
| Intervalo / Timeout | 30 s / 5 s | Consulta cada 30 s; espera 5 s |
| Umbral sano | 5 | 5 respuestas 200 seguidas → Healthy |
| Umbral no sano | 2 | 2 fallas seguidas → Unhealthy |

**3.2 · Application Load Balancer cloudcine-alb**

1. **EC2 → Balanceadores de carga → Crear balanceador de carga → Application Load Balancer → Crear**.
2. Nombre `cloudcine-alb`, esquema **Expuesto a Internet**, IPv4.
3. Mapeo de red: VPC por defecto; marca **us-east-1a** y **us-east-1b**.
4. Grupos de seguridad: **quita `default`** y elige `cloudcine-alb-sg`.
5. Oyente: HTTP `80` → **Reenviar a** `cloudcine-tg`.
6. Agrega las etiquetas → **Crear balanceador de carga**.
7. Espera a que pase de *Aprovisionando* a **Activo** (2–5 min) y copia el **Nombre de DNS**.

> **Es normal:** si abres el DNS ahora verás un `503`: todavía no hay instancias.

### Parte 4 · Auto Scaling Group

1. **EC2 → Grupos de Auto Scaling → Crear grupo de Auto Scaling**.
2. **Paso 1:** nombre `cloudcine-asg`, plantilla `cloudcine-web-lt`, versión **Default (1)**.
3. **Paso 2:** VPC por defecto; subredes de **us-east-1a** y **us-east-1b**; distribución **Equilibrado: mejor esfuerzo**.
4. **Paso 3:** **Asociar a un balanceador de carga existente** → grupo de destino `cloudcine-tg`.
   Marca **Activar las comprobaciones de estado de Elastic Load Balancing**. Período de gracia: `300` s.
5. **Paso 4:** deseada `2`, mínima `2`, máxima `4`. Política de **seguimiento de destino**: CPU promedio `50`, calentamiento `300` s.
6. **Paso 5:** sin notificaciones.
7. **Paso 6:** etiquetas `Proyecto=cloudcine`, `Clase=5`, `Entorno=dev` con **Etiquetar instancias nuevas**.
8. **Paso 7:** **Crear grupo de Auto Scaling**.

> **¿Por qué la comprobación de ELB?** Sin ella, el ASG solo revisa que la instancia esté encendida. Con ella, también la
> reemplaza si el backend deja de responder en `/salud/` (lo verás en la Parte 6.2).

### Parte 5 · Probar el balanceo

1. `cloudcine-asg` → **Administración de instancias**: 2 instancias `InService`, una por zona.
2. `cloudcine-tg` → **Destinos**: espera a que pasen de `initial` a **Healthy** (4–6 min: instalan Docker y construyen la imagen).
3. Abre `http://<DNS del ALB>/` (http, no https) y recarga con **Ctrl + F5**: la instancia y la zona alternan entre 1a y 1b.
4. Abre `http://<DNS del ALB>/salud/` (responde `OK`) y `http://<DNS del ALB>/api/info` (JSON).
5. Abre `http://<IP pública de una instancia>/`: **debe dar timeout**, porque `cloudcine-app-sg` solo acepta tráfico del ALB.

### Parte 6 · Simular fallas

**6.1 · Falla de la instancia**

1. **EC2 → Instancias** → selecciona una instancia del ASG → **Estado de la instancia → Terminar (eliminar) instancia**.
2. Recarga la página: **sigue funcionando** desde la otra zona.
3. En `cloudcine-tg` la instancia pasa a `draining`. En `cloudcine-asg` → **Actividad** verás *Terminating* y *Launching*.
4. En 1–3 min hay una instancia nueva en la zona vacía. Cuando esté Healthy, vuelven a alternar las 2 zonas.

**6.2 · Falla de la aplicación (la instancia sigue encendida)**

1. Abre **CloudShell** y ejecuta `curl -X POST http://<DNS del ALB>/admin/romper`. La respuesta dice qué instancia quedó en falla.
2. En `cloudcine-tg` esa instancia pasa a **Unhealthy** tras ~1 min y el ALB deja de enviarle tráfico.
3. En `cloudcine-asg` → **Actividad**, el ASG la termina y lanza otra, aunque nunca se apagó.

> `/admin/romper` no tiene autenticación: es solo para el laboratorio. Bórralo todo al terminar.

### ¿Cómo sé que terminé?

- [ ] Los 2 destinos de `cloudcine-tg` están **Healthy**.
- [ ] Al recargar, la página alterna entre 2 zonas.
- [ ] Con la IP pública de una instancia, la página **no** abre.
- [ ] Tras terminar una instancia, el ASG lanzó otra.
- [ ] Tras `/admin/romper`, el destino quedó Unhealthy y el ASG lo reemplazó.
- [ ] Borraste todos los recursos (ver Limpieza).

### Evidencia para entregar

- Captura de la página en us-east-1a y otra en us-east-1b (con el DNS del ALB en la barra de direcciones).
- Captura de `cloudcine-tg` con 2 destinos **Healthy**.
- Captura del timeout al abrir la IP pública de una instancia.
- Captura de la pestaña **Actividad** del ASG con el reemplazo de la instancia.

### Limpieza (en este orden)

1. **Grupos de Auto Scaling** → `cloudcine-asg` → Eliminar (escribe `delete`). Espera a que sus instancias queden *Terminada*.
2. **Balanceadores de carga** → `cloudcine-alb` → Eliminar (escribe `confirmar`).
3. **Grupos de destino** → `cloudcine-tg` → Eliminar.
4. **Plantillas de lanzamiento** → `cloudcine-web-lt` → Eliminar plantilla.
5. **Grupos de seguridad** → primero `cloudcine-app-sg` y luego `cloudcine-alb-sg`. Si no te deja, espera 2–5 min.
6. **Resource Groups & Tag Editor**: región us-east-1, etiqueta `Proyecto=cloudcine`. No debe quedar nada.

O, desde CloudShell: `./scripts/99-limpiar.sh`.

### Preguntas de cierre

1. ¿Por qué la IP pública de la instancia da timeout y el DNS del ALB no?
2. ¿Qué pasaría si las 2 instancias estuvieran en la misma AZ y esa AZ fallara?
3. ¿Por qué se borra primero el ASG y no el ALB o las instancias?
4. ¿Qué diferencia hay entre la comprobación de estado de EC2 y la de ELB en un ASG?
5. El viernes a las 20:00 se estrena una película. Además de la política de seguimiento de destino, ¿qué tipo de escalado agregarías y por qué?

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
| Los destinos quedan `Unhealthy` | Revisa que la ruta sea `/salud/` (con las barras) y que `cloudcine-app-sg` acepte HTTP 80 desde `cloudcine-alb-sg`. Espera 4–6 min: la instancia instala Docker y construye la imagen |
| Siguen `Unhealthy` después de 6 min | EC2 → instancia → **Acciones → Monitorear y solucionar problemas → Obtener registro del sistema**: ahí sale el error de `dnf`, `git clone`, `docker build` o `docker run` |
| Los destinos dicen "Request timed out" | La regla de `cloudcine-app-sg` no tiene como origen `cloudcine-alb-sg`, o el ALB quedó con el grupo `default` |
| El DNS del ALB da 503 | No hay destinos sanos todavía. Revisa el grupo de destino y la pestaña Actividad del ASG |
| El DNS del ALB no carga nada | Usa `http://` (no hay oyente HTTPS). Revisa que `cloudcine-alb-sg` permita HTTP 80 desde 0.0.0.0/0 y que el ALB esté Activo |
| La página siempre muestra la misma zona | Recarga con Ctrl + F5 o usa una ventana de incógnito: el navegador reutiliza la conexión |
| La página muestra un ID corto en vez de `i-…` | El contenedor no llega a IMDS: la plantilla debe tener **Límite de saltos de respuesta de metadatos = 2** |
| ¿Abro el puerto 8080? | No. El contenedor se publica en el puerto 80 de la instancia (`-p 80:8080`) |
| El ASG lanza y termina instancias sin parar | Fallan las comprobaciones de ELB. Corrige el grupo de destino o el grupo de seguridad; si la imagen tarda, sube el período de gracia a 600 s |
| El ASG no lanza instancias | Mira el error en la pestaña Actividad: suele ser una plantilla con subred incluida |
| En Git Bash, la ruta de salud queda como `C:/Program Files/Git/salud/` | `lib.sh` exporta `MSYS_NO_PATHCONV=1`; ejecuta los scripts con `./` desde Git Bash |
| `/admin/romper` responde 404 | `CHAOS_ENABLED=false` en la configuración |

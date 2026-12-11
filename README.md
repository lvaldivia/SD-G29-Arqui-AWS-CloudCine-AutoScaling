# CloudCine: backend para la Actividad 4 (ALB + Auto Scaling)

Backend en Python (Flask + gunicorn) empaquetado en Docker, para la guía
*Actividad 4 · CloudCine detrás de un balanceador*.

![Arquitectura de CloudCine: construcción de la AMI y solicitudes a través del ALB y el Auto Scaling Group](docs/arquitectura.svg)

- **1 · Construcción (una sola vez):** entras por Session Manager a `cloudcine-build`, clonas este repo y
  ejecutas `build.sh`. De esa instancia sacas la AMI `cloudcine-web-ami-v1`, que usa la plantilla `cloudcine-web-lt`.
- **2 · Solicitudes:** el usuario llama al DNS de `cloudcine-alb` (HTTP 80). El ALB reparte entre las instancias
  sanas de `cloudcine-tg`, que `cloudcine-asg` mantiene en us-east-1a y us-east-1b. En cada instancia, el puerto 80
  llega al contenedor en el 8080.
- **Puertos:** `cloudcine-alb-sg` abre HTTP 80 a internet; `cloudcine-app-sg` abre HTTP 80 solo desde el ALB.
  No se abre el 22 ni el 8080.

La misma arquitectura con los iconos oficiales de AWS:

![Arquitectura de CloudCine con iconos de AWS](docs/arquitectura-aws.svg)

La infraestructura se crea en la consola siguiendo los pasos de abajo. Este repo aporta el **backend** y
[`scripts/build.sh`](scripts/build.sh), que **construye la imagen Docker y la ejecuta en el puerto 80**.

## build.sh

En una instancia Amazon Linux 2023 (por ejemplo, conectado por Session Manager):

```bash
sudo dnf install -y docker git
sudo systemctl enable --now docker
cd ~
git clone https://github.com/lvaldivia/SD-G29-Arqui-AWS-CloudCine-AutoScaling.git
cd SD-G29-Arqui-AWS-CloudCine-AutoScaling
sudo ./scripts/build.sh        # o: sudo ./scripts/build.sh v2   para otra versión
curl -s localhost/salud/       # OK
curl -s localhost/api/info     # JSON con "instance_id": "i-..."
```

- Construye la imagen `cloudcine:<versión>` y la ejecuta con `-p 80:8080` y `--restart unless-stopped`
  (el contenedor vuelve a levantarse solo cada vez que la instancia arranca; por eso sirve para crear una AMI).
- Si ya había un contenedor `cloudcine`, lo reemplaza.

**Puertos:** la aplicación escucha en el 8080 dentro del contenedor y se publica en el **puerto 80** de la instancia.
Los grupos de seguridad, el grupo de destino y el ALB usan HTTP 80. No abras el 8080.

**Metadatos:** para que el contenedor lea el ID y la zona de la instancia (IMDSv2), la instancia y la plantilla deben tener
**Límite de saltos de respuesta de metadatos = 2**.

## Rutas

| Ruta | Respuesta |
|---|---|
| `GET /` | Página de CloudCine con la instancia, la zona, el tipo, la IP privada y la cartelera |
| `GET /salud/` | `OK` (200). Es la comprobación de estado de `cloudcine-tg` |
| `GET /api/info` | Metadatos de la instancia en JSON (se leen con IMDSv2) |
| `GET /api/peliculas`, `/api/peliculas/<id>` | Cartelera en JSON |
| `POST /admin/romper` / `POST /admin/reparar` | Hacen que `/salud/` responda 503 o vuelva a 200 (solo con `CHAOS_ENABLED=true`, el valor por defecto de `build.sh`). Sin autenticación: solo para el laboratorio |

Todas las respuestas llevan las cabeceras `X-CloudCine-Instance` y `X-CloudCine-AZ`.

## Laboratorio paso a paso (consola de AWS)

Son los mismos pasos de la guía. Duración: 60–75 min · Costo: < 0,25 USD · Región: **us-east-1** · Red: **VPC por defecto**.

### Antes de empezar

- Inicia sesión con tu **usuario administrador**, no con el root.
- Verifica que la región sea **us-east-1 (Norte de Virginia)** y que tu presupuesto de 10 USD siga activo.
- Si en la Actividad 3 dejaste una instancia encendida, termínala.

### Lo que vas a crear

| Recurso | Valor |
|---|---|
| Grupos de seguridad | `cloudcine-alb-sg`: HTTP 80 desde 0.0.0.0/0 · `cloudcine-app-sg`: HTTP 80 solo desde `cloudcine-alb-sg` |
| Rol de IAM | `cloudcine-ssm-role` · para EC2 · política `AmazonSSMManagedInstanceCore` (Session Manager) |
| Instancia de construcción | `cloudcine-build` · Amazon Linux 2023 · t3.micro · `cloudcine-app-sg` · `cloudcine-ssm-role` (temporal) |
| AMI | `cloudcine-web-ami-v1` · Amazon Linux 2023 + Docker + CloudCine |
| Plantilla de lanzamiento | `cloudcine-web-lt` · `cloudcine-web-ami-v1` · t3.micro · `cloudcine-app-sg` · límite de saltos de metadatos 2 |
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
3. No agregues SSH: entrarás por Session Manager, que no necesita puertos de entrada. Agrega las etiquetas y crea el grupo.

> **Comprueba:** el origen de la regla de `cloudcine-app-sg` es un ID de grupo de seguridad (`sg-…`), no un rango de IP.

### Parte 2 · Construir CloudCine con Session Manager

**2.1 · Rol de IAM para Session Manager**

1. **IAM → Roles → Crear rol**. Entidad de confianza **Servicio de AWS**, caso de uso **EC2**.
2. Marca la política `AmazonSSMManagedInstanceCore`.
3. Nombre `cloudcine-ssm-role`, agrega las etiquetas y haz clic en **Crear rol**.

**2.2 · Lanzar la instancia cloudcine-build**

1. **EC2 → Instancias → Lanzar instancias**. Nombre `cloudcine-build` y las etiquetas.
2. AMI **Amazon Linux 2023** (64 bits x86), tipo `t3.micro`, **Continuar sin un par de claves**.
3. Red: VPC por defecto, **Asignar automáticamente la IP pública: Habilitar**, grupo de seguridad existente `cloudcine-app-sg`.
4. **Detalles avanzados**: Perfil de instancia de IAM `cloudcine-ssm-role`, Versión de metadatos **Solo V2**,
   **Límite de saltos de respuesta de metadatos = `2`**.
5. **Lanzar instancia** y espera a que esté **En ejecución**.

**2.3 · Entrar por Session Manager**

1. Selecciona `cloudcine-build` → **Conectar** → pestaña **Administrador de sesiones** → **Conectar**.
2. Si el botón está deshabilitado, espera 1–2 min: el agente de SSM tarda en registrarse.

**2.4 · Clonar el repositorio y construir la imagen**

```bash
sudo dnf install -y docker git
sudo systemctl enable --now docker
cd ~
git clone https://github.com/lvaldivia/SD-G29-Arqui-AWS-CloudCine-AutoScaling.git
cd SD-G29-Arqui-AWS-CloudCine-AutoScaling
sudo ./scripts/build.sh
curl -s localhost/salud/        # OK
curl -s localhost/api/info      # "instance_id": "i-…"
```

> Si `instance_id` no empieza con `i-`, el límite de saltos de metadatos no está en 2.

**2.5 · Crear la AMI**

1. `exit` para cerrar la sesión. Selecciona `cloudcine-build` → **Acciones → Imagen y plantillas → Crear imagen**.
2. Nombre `cloudcine-web-ami-v1`, descripción `Amazon Linux 2023 + Docker + CloudCine v1`. Deja marcado **Reiniciar**.
3. **Etiquetar la imagen y las instantáneas juntas** con las etiquetas → **Crear imagen**.
4. **EC2 → AMI**: espera a que pase a **Disponible** (3–8 min).
5. Termina la instancia `cloudcine-build`.

> **¿Por qué una AMI?** Cada instancia del ASG arranca con CloudCine ya instalado y listo en 1–2 min.
> Para una versión nueva: otra AMI (`cloudcine-web-ami-v2`), una versión nueva de la plantilla y actualizar el ASG.

### Parte 3 · Plantilla de lanzamiento

1. **EC2 → Plantillas de lanzamiento → Crear plantilla de lanzamiento**. Nombre `cloudcine-web-lt`. Marca **Guía de Auto Scaling**.
2. AMI: **Mis AMI → De mi propiedad →** `cloudcine-web-ami-v1`. Tipo `t3.micro`. Sin par de claves.
3. Subred **No incluir en la plantilla**; grupo de seguridad `cloudcine-app-sg`.
4. Etiquetas de recursos para **Instancias** y **Volúmenes**.
5. **Detalles avanzados**: perfil `cloudcine-ssm-role` (opcional, para revisar instancias), metadatos **Solo V2**,
   **límite de saltos `2`**. **Datos de usuario vacío.**
6. **Crear plantilla de lanzamiento**.

### Parte 4 · Grupo de destino y balanceador

**4.1 · Grupo de destino cloudcine-tg**

1. **EC2 → Grupos de destino → Crear grupo de destino**. Tipo **Instancias**, nombre `cloudcine-tg`.
2. HTTP, puerto `80`, IPv4, VPC por defecto, HTTP1. Comprobación de estado: HTTP, ruta `/salud/`.
3. Agrega las etiquetas → **Siguiente**. **No registres instancias** → **Crear grupo de destino**.

| Comprobación de estado | Valor por defecto | Significa |
|---|---|---|
| Intervalo / Timeout | 30 s / 5 s | Consulta cada 30 s; espera 5 s |
| Umbral sano | 5 | 5 respuestas 200 seguidas → Healthy |
| Umbral no sano | 2 | 2 fallas seguidas → Unhealthy |

**4.2 · Application Load Balancer cloudcine-alb**

1. **EC2 → Balanceadores de carga → Crear → Application Load Balancer**.
2. Nombre `cloudcine-alb`, **Expuesto a Internet**, IPv4. Subredes de **us-east-1a** y **us-east-1b**.
3. Grupos de seguridad: **quita `default`** y elige `cloudcine-alb-sg`.
4. Oyente HTTP `80` → **Reenviar a** `cloudcine-tg`. Etiquetas → **Crear balanceador de carga**.
5. Espera a que esté **Activo** (2–5 min) y copia el **Nombre de DNS**. Un `503` ahora es normal: aún no hay instancias.

### Parte 5 · Auto Scaling Group

1. **EC2 → Grupos de Auto Scaling → Crear**. Nombre `cloudcine-asg`, plantilla `cloudcine-web-lt` (Default).
2. Subredes de **us-east-1a** y **us-east-1b**; distribución **Equilibrado: mejor esfuerzo**.
3. **Asociar a un balanceador existente** → `cloudcine-tg`. **Activar las comprobaciones de estado de ELB**, gracia `300` s.
4. Capacidad deseada `2`, mínima `2`, máxima `4`. **Seguimiento de destino**: CPU promedio `50`, calentamiento `300` s.
5. Sin notificaciones. Etiquetas con **Etiquetar instancias nuevas**. **Crear grupo de Auto Scaling**.

### Parte 6 · Probar el balanceo

1. `cloudcine-asg` → **Administración de instancias**: 2 instancias `InService`, una por zona.
2. `cloudcine-tg` → **Destinos**: espera a que pasen a **Healthy** (2–4 min).
3. Abre `http://<DNS del ALB>/` y recarga con **Ctrl + F5**: la instancia y la zona alternan entre 1a y 1b.
4. `http://<DNS del ALB>/salud/` responde `OK`; `/api/info` muestra el JSON.
5. `http://<IP pública de una instancia>/` **debe dar timeout**: `cloudcine-app-sg` solo acepta tráfico del ALB.

### Parte 7 · Simular fallas

**7.1 · Falla de la instancia**

1. Termina una instancia del ASG. La página **sigue funcionando** desde la otra zona.
2. En `cloudcine-tg` pasa a `draining`; en `cloudcine-asg` → **Actividad** verás *Terminating* y *Launching*.
3. En 1–3 min hay una instancia nueva en la zona vacía.

**7.2 · Falla de la aplicación (la instancia sigue encendida)**

1. En **CloudShell**: `curl -X POST http://<DNS del ALB>/admin/romper`. La respuesta dice qué instancia quedó en falla.
2. Esa instancia pasa a **Unhealthy** en ~1 min y el ALB deja de enviarle tráfico.
3. El ASG la termina y lanza otra, aunque nunca se apagó (comprobación de ELB).

### ¿Cómo sé que terminé?

- [ ] En Session Manager, `curl localhost/api/info` mostró un ID `i-…`.
- [ ] La AMI `cloudcine-web-ami-v1` está **Disponible**.
- [ ] Los 2 destinos de `cloudcine-tg` están **Healthy** y la página alterna entre 2 zonas.
- [ ] Con la IP pública de una instancia, la página **no** abre.
- [ ] El ASG reemplazó la instancia terminada y la que falló con `/admin/romper`.
- [ ] Borraste todos los recursos.

### Evidencia para entregar

- Terminal de Session Manager con la salida de `build.sh` y de `curl localhost/api/info`.
- Página en us-east-1a y en us-east-1b (con el DNS del ALB en la barra de direcciones).
- `cloudcine-tg` con 2 destinos **Healthy**.
- Timeout al abrir la IP pública de una instancia.
- Pestaña **Actividad** del ASG con el reemplazo.

### Limpieza (en este orden)

1. `cloudcine-asg` → Eliminar. Espera a que sus instancias queden *Terminada*.
2. `cloudcine-alb` → Eliminar.
3. `cloudcine-tg` → Eliminar.
4. `cloudcine-web-lt` → Eliminar plantilla.
5. **AMI** `cloudcine-web-ami-v1` → **Anular el registro**; luego borra su **instantánea**.
6. Verifica que `cloudcine-build` esté *Terminada*.
7. Grupos de seguridad: primero `cloudcine-app-sg`, luego `cloudcine-alb-sg` (si no te deja, espera 2–5 min).
8. **IAM → Roles** → `cloudcine-ssm-role` → Eliminar.
9. **Tag Editor**: etiqueta `Proyecto=cloudcine` en us-east-1. No debe quedar nada.

### Preguntas de cierre

1. ¿Por qué la IP pública de la instancia da timeout y el DNS del ALB no?
2. ¿Qué pasaría si las 2 instancias estuvieran en la misma AZ y esa AZ fallara?
3. ¿Por qué se borra primero el ASG y no el ALB o las instancias?
4. ¿Qué diferencia hay entre la comprobación de estado de EC2 y la de ELB en un ASG?
5. ¿Qué ventaja tiene una AMI con CloudCine ya instalado frente a instalarlo con datos de usuario en cada arranque? ¿Y qué desventaja?
6. El viernes a las 20:00 se estrena una película. Además del seguimiento de destino, ¿qué tipo de escalado agregarías y por qué?

## Estructura

```
cloudcine/            código Flask (metadatos IMDSv2, cartelera, plantilla HTML)
tests/                pruebas con pytest
Dockerfile            imagen python:3.12-slim (ECR Public), usuario sin privilegios, HEALTHCHECK
gunicorn.conf.py      configuración del servidor
docker-compose.yml    simulación local: nginx (en el papel del ALB) + 2 "instancias"
scripts/build.sh      construye la imagen y ejecuta el contenedor en el puerto 80
```

## Probar en tu PC

```bash
docker compose up --build
# http://localhost:8080  → alterna entre i-local-1a y i-local-1b
```

Pruebas:

```bash
docker run --rm -v "$PWD:/src" -w /src python:3.12-slim \
  sh -c "pip install -q -r requirements-dev.txt && pytest -q"
```

## Problemas frecuentes

| Problema | Solución |
|---|---|
| El botón **Conectar** de Session Manager está deshabilitado | Falta el rol `cloudcine-ssm-role` (Acciones → Seguridad → Modificar rol de IAM) o la IP pública. Espera 1–2 min |
| `build.sh`: "docker: command not found" o permiso denegado | Instala Docker (`sudo dnf install -y docker`, `sudo systemctl enable --now docker`) y usa `sudo` |
| `/api/info` muestra un ID corto en vez de `i-…` | Límite de saltos de metadatos en 1: cámbialo a 2 en la instancia (Acciones → Configuración de la instancia → Modificar opciones de metadatos) y en la plantilla |
| Los destinos quedan `Unhealthy` | Revisa la ruta `/salud/` (con las barras) y que `cloudcine-app-sg` acepte HTTP 80 desde `cloudcine-alb-sg` |
| Las instancias del ASG no responden | La AMI se creó sin el contenedor en ejecución: comprueba `curl localhost/salud/` en `cloudcine-build` y crea otra AMI |
| ¿Abro el puerto 8080? | No. El contenedor se publica en el puerto 80 de la instancia (`-p 80:8080`) |
| Los destinos dicen "Request timed out" | `cloudcine-app-sg` no tiene como origen `cloudcine-alb-sg`, o el ALB quedó con el grupo `default` |
| El DNS del ALB da 503 | No hay destinos sanos todavía |
| La página siempre muestra la misma zona | Ctrl + F5 o ventana de incógnito: el navegador reutiliza la conexión |
| El ASG no lanza instancias | Mira la pestaña Actividad: suele ser una plantilla con subred incluida o una AMI que ya no existe |
| `/admin/romper` responde 404 | El contenedor se lanzó con `CHAOS_ENABLED=false` |

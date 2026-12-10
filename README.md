# CloudCine: backend para la Actividad 4 (ALB + Auto Scaling)

Backend en Python (Flask + gunicorn) empaquetado en Docker. Corre en las instancias EC2 de la guía
*Actividad 4 · CloudCine detrás de un balanceador*.

```
Usuario ─► cloudcine-alb (HTTP 80, us-east-1a / us-east-1b) ─► cloudcine-tg ─► EC2 (Docker) en 1a | EC2 (Docker) en 1b
                                                                               └──────── cloudcine-asg ────────┘
```

La infraestructura (grupos de seguridad, plantilla de lanzamiento, grupo de destino, ALB y ASG) se crea en la consola
siguiendo los pasos de abajo. Este repo solo aporta el **backend** y el script que **construye y ejecuta la imagen Docker**.

## Scripts

| Script | Qué hace |
|---|---|
| [`scripts/build.sh`](scripts/build.sh) | Construye la imagen `cloudcine:<versión>` y la ejecuta con `-p 80:8080`. Si ya había un contenedor, lo reemplaza |
| [`scripts/user-data.sh`](scripts/user-data.sh) | Datos de usuario de la plantilla: instala Docker y git, clona este repo y ejecuta `build.sh` |

En una instancia ya creada (Amazon Linux 2023), a mano:

```bash
sudo dnf install -y docker git
sudo systemctl enable --now docker
git clone https://github.com/lvaldivia/SD-G29-Arqui-AWS-CloudCine-AutoScaling.git
cd SD-G29-Arqui-AWS-CloudCine-AutoScaling
sudo ./scripts/build.sh        # o: sudo ./scripts/build.sh v2   para otra versión
```

**Puertos:** la aplicación escucha en el 8080 dentro del contenedor y se publica en el **puerto 80** de la instancia.
Los grupos de seguridad, el grupo de destino y el ALB usan HTTP 80. No abras el 8080.

**Metadatos:** para que el contenedor lea el ID y la zona de la instancia (IMDSv2), la instancia o la plantilla debe tener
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
8. **Datos de usuario**: pega [`scripts/user-data.sh`](scripts/user-data.sh):

   ```bash
   #!/bin/bash
   # Datos de usuario de la plantilla de lanzamiento: despliega CloudCine desde GitHub.
   dnf install -y docker git
   systemctl enable --now docker
   git clone https://github.com/lvaldivia/SD-G29-Arqui-AWS-CloudCine-AutoScaling.git /opt/cloudcine
   bash /opt/cloudcine/scripts/build.sh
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

### Preguntas de cierre

1. ¿Por qué la IP pública de la instancia da timeout y el DNS del ALB no?
2. ¿Qué pasaría si las 2 instancias estuvieran en la misma AZ y esa AZ fallara?
3. ¿Por qué se borra primero el ASG y no el ALB o las instancias?
4. ¿Qué diferencia hay entre la comprobación de estado de EC2 y la de ELB en un ASG?
5. El viernes a las 20:00 se estrena una película. Además de la política de seguimiento de destino, ¿qué tipo de escalado agregarías y por qué?

## Estructura

```
cloudcine/            código Flask (metadatos IMDSv2, cartelera, plantilla HTML)
tests/                pruebas con pytest
Dockerfile            imagen python:3.12-slim (ECR Public), usuario sin privilegios, HEALTHCHECK
gunicorn.conf.py      configuración del servidor
docker-compose.yml    simulación local: nginx (en el papel del ALB) + 2 "instancias"
scripts/              build.sh y user-data.sh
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
| `/admin/romper` responde 404 | El contenedor se lanzó con `CHAOS_ENABLED=false` |

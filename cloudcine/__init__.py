"""CloudCine: backend web para la Actividad 4 (ALB + Auto Scaling Group).

Rutas:
  GET  /                 Página de CloudCine con la instancia y la zona que respondió
  GET  /salud/           Comprobación de estado del grupo de destino (200 OK / 503)
  GET  /api/info         Metadatos de la instancia en JSON
  GET  /api/peliculas    Cartelera en JSON
  GET  /api/peliculas/N  Una película
  POST /admin/romper     Hace que /salud/ responda 503 (solo si CHAOS_ENABLED=true)
  POST /admin/reparar    Vuelve a dejar /salud/ en 200
"""
import os
import tempfile
from datetime import datetime, timezone

from flask import Flask, abort, jsonify, render_template

from . import peliculas
from .metadata import get_metadata

APP_VERSION = os.getenv("APP_VERSION", "dev")
STARTED_AT = datetime.now(timezone.utc)
# Marcador en disco: lo comparten todos los workers de gunicorn del contenedor.
FALLA_FILE = os.getenv("FALLA_FILE", os.path.join(tempfile.gettempdir(), "cloudcine-falla"))


def _chaos_enabled():
    return os.getenv("CHAOS_ENABLED", "false").lower() in ("1", "true", "yes")


def create_app():
    app = Flask(__name__)
    app.url_map.strict_slashes = False

    def roto():
        return os.path.exists(FALLA_FILE)

    def info():
        md = get_metadata()
        return {
            **md,
            "version": APP_VERSION,
            "pid": os.getpid(),
            "uptime_s": int((datetime.now(timezone.utc) - STARTED_AT).total_seconds()),
            "saludable": not roto(),
        }

    @app.after_request
    def headers(resp):
        md = get_metadata()
        resp.headers["X-CloudCine-Instance"] = md["instance_id"]
        resp.headers["X-CloudCine-AZ"] = md["availability_zone"]
        resp.headers["Cache-Control"] = "no-store"
        return resp

    @app.get("/")
    def index():
        return render_template(
            "index.html", info=info(), peliculas=peliculas.listar(), chaos=_chaos_enabled()
        )

    @app.get("/salud/")
    def salud():
        if roto():
            return "FALLA\n", 503, {"Content-Type": "text/plain"}
        return "OK\n", 200, {"Content-Type": "text/plain"}

    @app.get("/api/info")
    def api_info():
        return jsonify(info())

    @app.get("/api/peliculas")
    def api_peliculas():
        return jsonify(peliculas.listar())

    @app.get("/api/peliculas/<int:pelicula_id>")
    def api_pelicula(pelicula_id):
        p = peliculas.obtener(pelicula_id)
        if p is None:
            abort(404)
        return jsonify(p)

    def cambiar_estado(romper):
        if not _chaos_enabled():
            abort(404)
        if romper:
            open(FALLA_FILE, "w").close()
        elif os.path.exists(FALLA_FILE):
            os.remove(FALLA_FILE)
        return jsonify({"instance_id": get_metadata()["instance_id"], "saludable": not romper})

    @app.post("/admin/romper")
    def romper():
        return cambiar_estado(True)

    @app.post("/admin/reparar")
    def reparar():
        return cambiar_estado(False)

    return app

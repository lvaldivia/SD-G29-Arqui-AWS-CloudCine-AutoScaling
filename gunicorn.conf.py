import os

bind = f"0.0.0.0:{os.getenv('PORT', '8080')}"
workers = int(os.getenv("WEB_CONCURRENCY", "2"))
threads = int(os.getenv("GUNICORN_THREADS", "2"))
timeout = 30
# El ALB mantiene conexiones abiertas hasta 60 s: keepalive mayor evita 502 intermitentes.
keepalive = 65
accesslog = "-"
errorlog = "-"

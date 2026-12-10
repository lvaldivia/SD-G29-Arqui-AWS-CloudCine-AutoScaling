"""Lectura de metadatos de la instancia EC2 con IMDSv2.

Dentro de Docker el contenedor llega a IMDS a través de un salto extra de red,
por eso la plantilla de lanzamiento usa HttpPutResponseHopLimit=2.
Fuera de AWS (por ejemplo en docker compose) se usan las variables de entorno
INSTANCE_ID y AVAILABILITY_ZONE o, en su defecto, el hostname del contenedor.
"""
import os
import socket
import threading
import urllib.request

IMDS_URL = os.getenv("IMDS_URL", "http://169.254.169.254/latest")
IMDS_TIMEOUT = float(os.getenv("IMDS_TIMEOUT", "1"))

_lock = threading.Lock()
_cache = None


def _imds_enabled():
    return os.getenv("IMDS_ENABLED", "true").lower() in ("1", "true", "yes")


def _token():
    req = urllib.request.Request(
        f"{IMDS_URL}/api/token",
        method="PUT",
        headers={"X-aws-ec2-metadata-token-ttl-seconds": "300"},
    )
    with urllib.request.urlopen(req, timeout=IMDS_TIMEOUT) as r:
        return r.read().decode()


def _get(path, token):
    req = urllib.request.Request(
        f"{IMDS_URL}/meta-data/{path}",
        headers={"X-aws-ec2-metadata-token": token},
    )
    with urllib.request.urlopen(req, timeout=IMDS_TIMEOUT) as r:
        return r.read().decode()


def _load():
    data = {
        "instance_id": os.getenv("INSTANCE_ID", socket.gethostname()),
        "availability_zone": os.getenv("AVAILABILITY_ZONE", "local"),
        "instance_type": os.getenv("INSTANCE_TYPE", "-"),
        "private_ip": os.getenv("PRIVATE_IP", "-"),
        "source": "env",
    }
    if not _imds_enabled():
        return data
    try:
        token = _token()
        data.update(
            instance_id=_get("instance-id", token),
            availability_zone=_get("placement/availability-zone", token),
            instance_type=_get("instance-type", token),
            private_ip=_get("local-ipv4", token),
            source="imds",
        )
    except OSError:
        # Sin IMDS (local o hop limit = 1): nos quedamos con los valores de entorno.
        pass
    return data


def get_metadata():
    """Devuelve los metadatos; se consultan una sola vez por proceso."""
    global _cache
    if _cache is None:
        with _lock:
            if _cache is None:
                _cache = _load()
    return _cache


def reset_cache():
    global _cache
    _cache = None

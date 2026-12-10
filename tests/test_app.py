import pytest

from cloudcine import create_app
from cloudcine import metadata


@pytest.fixture
def client(monkeypatch, tmp_path):
    monkeypatch.setenv("IMDS_ENABLED", "false")
    monkeypatch.setenv("INSTANCE_ID", "i-test123")
    monkeypatch.setenv("AVAILABILITY_ZONE", "us-east-1a")
    monkeypatch.setattr("cloudcine.FALLA_FILE", str(tmp_path / "falla"))
    metadata.reset_cache()
    app = create_app()
    app.testing = True
    yield app.test_client()
    metadata.reset_cache()


def test_index_muestra_instancia_y_zona(client):
    r = client.get("/")
    assert r.status_code == 200
    html = r.get_data(as_text=True)
    assert "i-test123" in html and "us-east-1a" in html
    assert r.headers["X-CloudCine-Instance"] == "i-test123"
    assert r.headers["Cache-Control"] == "no-store"


def test_salud_con_y_sin_barra(client):
    for ruta in ("/salud/", "/salud"):
        r = client.get(ruta)
        assert r.status_code == 200
        assert r.get_data(as_text=True).strip() == "OK"


def test_api(client):
    assert client.get("/api/info").get_json()["availability_zone"] == "us-east-1a"
    assert len(client.get("/api/peliculas").get_json()) >= 1
    assert client.get("/api/peliculas/1").status_code == 200
    assert client.get("/api/peliculas/999").status_code == 404


def test_admin_deshabilitado_por_defecto(client, monkeypatch):
    monkeypatch.delenv("CHAOS_ENABLED", raising=False)
    assert client.post("/admin/romper").status_code == 404


def test_romper_y_reparar(client, monkeypatch):
    monkeypatch.setenv("CHAOS_ENABLED", "true")
    assert client.post("/admin/romper").status_code == 200
    assert client.get("/salud/").status_code == 503
    assert client.get("/api/info").get_json()["saludable"] is False
    assert client.post("/admin/reparar").status_code == 200
    assert client.get("/salud/").status_code == 200

"""Cartelera de ejemplo de CloudCine (datos en memoria)."""

PELICULAS = [
    {"id": 1, "titulo": "Zona de Disponibilidad", "genero": "Thriller", "duracion": 118,
     "funciones": ["17:30", "20:00", "22:30"], "estreno": True},
    {"id": 2, "titulo": "El Balanceador", "genero": "Acción", "duracion": 104,
     "funciones": ["16:00", "18:45", "21:15"], "estreno": False},
    {"id": 3, "titulo": "Escalado Automático", "genero": "Ciencia ficción", "duracion": 131,
     "funciones": ["15:30", "19:00"], "estreno": False},
    {"id": 4, "titulo": "La Última Instancia", "genero": "Drama", "duracion": 97,
     "funciones": ["18:00", "20:30"], "estreno": False},
]


def listar():
    return PELICULAS


def obtener(pelicula_id):
    return next((p for p in PELICULAS if p["id"] == pelicula_id), None)

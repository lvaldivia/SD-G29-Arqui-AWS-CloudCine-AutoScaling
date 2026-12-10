# CloudCine - backend Flask servido por gunicorn
# Imagen oficial de Python desde ECR Public (sin límites de descarga de Docker Hub)
FROM public.ecr.aws/docker/library/python:3.12-slim

ENV PYTHONDONTWRITEBYTECODE=1 \
    PYTHONUNBUFFERED=1 \
    PORT=8080

WORKDIR /app
COPY requirements.txt .
RUN pip install --no-cache-dir -r requirements.txt

COPY gunicorn.conf.py .
COPY cloudcine ./cloudcine

ARG APP_VERSION=dev
ENV APP_VERSION=${APP_VERSION}

RUN useradd --create-home --uid 10001 cloudcine
USER cloudcine

EXPOSE 8080
HEALTHCHECK --interval=30s --timeout=3s --start-period=10s --retries=3 \
  CMD python -c "import urllib.request,os; urllib.request.urlopen(f'http://127.0.0.1:{os.environ[\"PORT\"]}/salud/', timeout=2)"

CMD ["gunicorn", "-c", "gunicorn.conf.py", "cloudcine:create_app()"]

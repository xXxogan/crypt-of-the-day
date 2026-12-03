ARG PYTHON_IMAGE=python:3.14-slim@sha256:f57c4c23b985d95deea5bc5249e2f9c8a512b4cc9d5d3fd31900cbd2f5f0a604
FROM ${PYTHON_IMAGE} AS dependencies
WORKDIR /service/backend
COPY backend/pyproject.toml backend/uv.lock ./
RUN pip install --no-cache-dir uv==0.13.7 \
    && uv sync --frozen --no-dev --no-install-project --no-managed-python

FROM ${PYTHON_IMAGE}
ENV PATH="/service/backend/.venv/bin:${PATH}" \
    PYTHONPATH=/service/backend/src \
    PYTHONDONTWRITEBYTECODE=1 \
    PYTHONUNBUFFERED=1 \
    DJANGO_SETTINGS_MODULE=crypt_backend.settings_deploy \
    CRYPT_DB_PATH=/data/game.sqlite3 \
    CRYPT_VERIFIER_EXECUTABLE=/usr/local/bin/crypt-verify
WORKDIR /service/backend
RUN install -d -o 10001 -g 10001 /data
COPY --from=dependencies /service/backend/.venv ./.venv
COPY backend/manage.py ./manage.py
COPY backend/src/ ./src/
COPY --chmod=0555 verify /usr/local/bin/crypt-verify
USER 10001:10001
EXPOSE 8000
CMD ["sh", "-c", "test -x \"$CRYPT_VERIFIER_EXECUTABLE\" && python manage.py migrate --noinput && exec gunicorn --no-control-socket --workers=1 --threads=2 --bind=0.0.0.0:8000 crypt_backend.wsgi:application"]

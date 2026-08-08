# Imagem do pipeline de captura/transformação/exportação.
FROM python:3.12-slim AS builder

WORKDIR /build
COPY pyproject.toml README.md ./
COPY src ./src
RUN python -m venv /opt/venv \
 && /opt/venv/bin/pip install --no-cache-dir --upgrade pip \
 && /opt/venv/bin/pip install --no-cache-dir .

FROM python:3.12-slim

ENV PYTHONUNBUFFERED=1 \
    PYTHONDONTWRITEBYTECODE=1 \
    PATH="/opt/venv/bin:${PATH}" \
    SQL_DIR=/app/sql \
    SQL_TRANSFORM_DIR=/app/sql/transform \
    EXPORT_DIR=/app/exports

RUN groupadd --gid 10001 erp \
 && useradd --uid 10001 --gid 10001 --no-create-home --shell /usr/sbin/nologin erp

COPY --from=builder /opt/venv /opt/venv
COPY sql /app/sql

RUN mkdir -p /app/exports && chown -R 10001:10001 /app/exports

WORKDIR /app
USER 10001:10001

HEALTHCHECK --interval=60s --timeout=10s --start-period=10s --retries=3 \
    CMD ["erp-capture", "--help"]

ENTRYPOINT ["erp-capture"]
CMD ["status"]

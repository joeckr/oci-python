FROM public.ecr.aws/awsguru/aws-lambda-adapter:1.1.0 AS lambda-adapter

FROM ghcr.io/astral-sh/uv:0.13-python3.14-alpine AS builder

WORKDIR /app

COPY src/pyproject.toml src/uv.lock ./

RUN uv sync --frozen --no-dev

COPY src/. .

FROM docker.io/library/alpine:3.25

ARG VERSION=3.14

RUN apk add --no-cache \
    python3~=${VERSION} \
    libstdc++~=15.2 \
    curl~=8

RUN ln -sf /usr/bin/python3 /usr/bin/python && \
    mkdir -p /usr/local/bin && \
    ln -sf /usr/bin/python3 /usr/local/bin/python3

COPY --from=lambda-adapter /lambda-adapter /opt/extensions/lambda-adapter

WORKDIR /app

COPY --from=builder /app /app
ENV PATH=/app/.venv/bin:$PATH \
    AWS_LWA_PORT=8000

RUN chgrp -R 0 /app && \
    chmod -R g+rwX /app
USER 1031

EXPOSE 8000
CMD ["fastapi", "run", "main.py", "--port", "8000", "--proxy-headers"]

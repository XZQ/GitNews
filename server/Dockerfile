# Pinned by digest for reproducible builds. uv >= 0.10 no longer publishes
# versioned python-bundled tags, so upgrade by pulling the floating tag, taking
# its repo digest, and updating this line together with uv.lock.
FROM ghcr.io/astral-sh/uv:python3.12-bookworm-slim@sha256:e5b65587bce7de595f299855d7385fe7fca39b8a74baa261ba1b7147afa78e58

ENV PYTHONDONTWRITEBYTECODE=1 \
    PYTHONUNBUFFERED=1 \
    GITHUB_NEWS_DB=/data/github_news_server.db

WORKDIR /app
COPY pyproject.toml uv.lock ./
RUN uv sync --frozen --no-dev
COPY app ./app

EXPOSE 8080
VOLUME ["/data"]
# --no-sync: the image already holds the locked production environment; a plain
# `uv run` re-syncs the default (dev) groups and needs network access at start.
CMD ["uv", "run", "--no-sync", "uvicorn", "app.main:app", "--host", "0.0.0.0", "--port", "8080"]

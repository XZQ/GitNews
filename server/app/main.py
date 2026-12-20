from __future__ import annotations

import math
from collections.abc import AsyncIterator
from contextlib import asynccontextmanager
from typing import Any

from fastapi import FastAPI, Request, Response
from fastapi.encoders import jsonable_encoder
from fastapi.exception_handlers import request_validation_exception_handler
from fastapi.exceptions import RequestValidationError
from fastapi.middleware.cors import CORSMiddleware
from fastapi.responses import JSONResponse

from .ai_enrichment_quota import prune_enrichment_usage
from .ai_enrichment_service import AiEnrichmentService
from .collaboration_service import CollaborationService
from .config import Settings
from .db import Database
from .feeds import FeedIngestor
from .gharchive_service import GhArchiveService
from .models import HealthResponse
from .push_service import PushService
from .routers import ai_enrichment, collaboration, gharchive, news, push, sync
from .runtime import IngestionService, Scheduler
from .sync_service import SyncService


def _json_safe(value: Any) -> Any:
    """Keep an error body renderable: stringify NaN/Infinity, escape lone surrogates."""
    if isinstance(value, float) and not math.isfinite(value):
        return repr(value)
    if isinstance(value, str):
        try:
            value.encode("utf-8")
        except UnicodeEncodeError:
            # A rejected lone surrogate is echoed in the error's own "input".
            return value.encode("utf-8", "backslashreplace").decode("utf-8")
        return value
    if isinstance(value, dict):
        return {key: _json_safe(item) for key, item in value.items()}
    if isinstance(value, (list, tuple)):
        return [_json_safe(item) for item in value]
    return value


def create_app(settings: Settings | None = None) -> FastAPI:
    resolved = settings or Settings.from_env()
    database = Database(resolved.database_path)
    database.initialize()
    prune_enrichment_usage(database)
    feeds = FeedIngestor(database, resolved.request_timeout_seconds)
    push_service = PushService(
        database,
        resolved.request_timeout_seconds,
        allow_private_webhooks=resolved.webhook_allow_private,
    )
    ingestion = IngestionService(database, feeds, push_service)
    scheduler = Scheduler(resolved, ingestion, push_service)

    @asynccontextmanager
    async def lifespan(app: FastAPI) -> AsyncIterator[None]:
        scheduler.start()
        try:
            yield
        finally:
            await scheduler.stop()

    app = FastAPI(
        title="AI资讯 Self-hosted Server",
        version="0.1.0",
        lifespan=lifespan,
    )
    app.add_middleware(
        CORSMiddleware,
        allow_origins=resolved.cors_origins,
        allow_methods=["*"],
        allow_headers=["*"],
    )
    app.state.settings = resolved
    app.state.database = database
    app.state.feeds = feeds
    app.state.push = push_service
    app.state.ingestion = ingestion
    app.state.sync = SyncService(database)
    app.state.collaboration = CollaborationService(database)
    app.state.gharchive = GhArchiveService(database, resolved.request_timeout_seconds)
    app.state.ai_enrichment = AiEnrichmentService(database, resolved)

    @app.exception_handler(RequestValidationError)
    async def validation_error_handler(request: Request, exc: RequestValidationError) -> Response:
        # The default 422 body echoes the offending input. A NaN/Infinity token in
        # it cannot be rendered as strict JSON, and a lone surrogate cannot be
        # encoded as UTF-8; either would turn the client's rejected request into
        # a 500. Fall back to a body with those values made renderable and keep
        # every other validation error byte-for-byte default.
        try:
            return await request_validation_exception_handler(request, exc)
        except ValueError:
            return JSONResponse(
                status_code=422, content={"detail": jsonable_encoder(_json_safe(exc.errors()))}
            )

    @app.get("/health", response_model=HealthResponse, tags=["operations"])
    def health(request: Request) -> HealthResponse:
        return HealthResponse(
            status="ok",
            database=request.app.state.database.health(),
            scheduler_enabled=resolved.scheduler_enabled,
        )

    for router in (
        news.router,
        sync.router,
        collaboration.router,
        push.router,
        gharchive.router,
        ai_enrichment.router,
    ):
        app.include_router(router)
    return app


# `uvicorn app.main:app` 兼容入口。PEP 562 惰性构造:import 本模块不再
# 触发 Settings.from_env()(它会在缺少 master key 时 fail-fast),
# 测试与工具可安全 import create_app 而不要求环境变量就绪。
_app: FastAPI | None = None


def __getattr__(name: str) -> FastAPI:
    global _app  # noqa: PLW0603 - module-level singleton for the ASGI entrypoint
    if name == "app":
        if _app is None:
            _app = create_app()
        return _app
    raise AttributeError(name)

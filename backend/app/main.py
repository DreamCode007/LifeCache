"""LifeCache x Kin companion service (FastAPI)."""
from __future__ import annotations

import logging
from contextlib import asynccontextmanager
from typing import AsyncIterator

import httpx
from fastapi import FastAPI, Request
from fastapi.middleware.cors import CORSMiddleware
from fastapi.responses import JSONResponse

from .api.v1 import api_router
from .config import get_settings
from .core.groq_client import GroqClient
from .core.rate_limit import SlidingWindowLimiter
from .core.supabase_client import SupabaseRest

log = logging.getLogger("lifecache")


@asynccontextmanager
async def lifespan(app: FastAPI) -> AsyncIterator[None]:
    settings = get_settings()
    settings.validate_for_startup()
    http = httpx.AsyncClient(limits=httpx.Limits(max_connections=100, max_keepalive_connections=20))
    app.state.http = http
    app.state.groq = GroqClient(settings, http)
    app.state.supabase = SupabaseRest(settings, http)
    app.state.limiter = SlidingWindowLimiter(settings.rate_limit_per_minute)
    log.info(
        "started env=%s auth=%s llm=%s supabase=%s",
        settings.app_env,
        "disabled" if settings.auth_disabled else "jwt",
        "on" if app.state.groq.available else "template-only",
        "on" if app.state.supabase.configured else "off",
    )
    try:
        yield
    finally:
        await http.aclose()


def create_app() -> FastAPI:
    settings = get_settings()
    app = FastAPI(title="LifeCache x Kin API", version="1.0.0", lifespan=lifespan)
    if settings.cors_origin_list:
        app.add_middleware(
            CORSMiddleware,
            allow_origins=settings.cors_origin_list,
            allow_methods=["GET", "POST", "DELETE"],
            allow_headers=["Authorization", "Content-Type"],
        )

    @app.exception_handler(Exception)
    async def unhandled(_request: Request, exc: Exception) -> JSONResponse:  # pragma: no cover - safety net
        log.exception("unhandled error: %s", type(exc).__name__)
        return JSONResponse(status_code=500, content={"detail": "internal server error"})

    @app.get("/healthz", tags=["meta"])
    async def healthz() -> dict[str, object]:
        return {
            "status": "ok",
            "llm": app.state.groq.available,
            "cloud_sync": app.state.supabase.configured,
        }

    app.include_router(api_router)
    return app


app = create_app()

"""FastAPI entrypoint for the DevHub Automation API."""

from __future__ import annotations

from contextlib import asynccontextmanager
import json
from pathlib import Path
import time
from typing import Any

from fastapi import FastAPI, Request
from fastapi.middleware.cors import CORSMiddleware
from fastapi.responses import JSONResponse, Response
from prometheus_client import (
    CONTENT_TYPE_LATEST,
    CollectorRegistry,
    Counter,
    GCCollector,
    Histogram,
    ProcessCollector,
    generate_latest,
)
import uvicorn

from app.config import Settings, get_settings
from app.routes.environments import router as environments_router
from app.services.environment_service import EnvironmentService

START_TIME = time.monotonic()


def _log_event(level: str, event: str, service: str, **fields: Any) -> None:
    print(
        json.dumps({"level": level, "event": event, "service": service, **fields}),
        flush=True,
    )


def _configure_metrics(app: FastAPI) -> None:
    """Attaches an isolated Prometheus CollectorRegistry and RED HTTP middleware."""
    registry = CollectorRegistry()
    ProcessCollector(registry=registry)
    GCCollector(registry=registry)

    http_requests_total = Counter(
        "http_requests_total",
        "Total HTTP requests served by DevHub Automation API",
        ["method", "route", "status_code"],
        registry=registry,
    )
    http_request_duration_seconds = Histogram(
        "http_request_duration_seconds",
        "Duration of HTTP requests in seconds",
        ["method", "route", "status_code"],
        buckets=(0.005, 0.01, 0.025, 0.05, 0.1, 0.25, 0.5, 1.0, 2.5),
        registry=registry,
    )

    @app.middleware("http")
    async def record_http_metrics(request: Request, call_next: Any) -> Any:
        started_at = time.perf_counter()
        status_code = 500
        try:
            response = await call_next(request)
            status_code = response.status_code
            return response
        finally:
            route = request.scope.get("route")
            route_label = getattr(route, "path", None) or request.url.path
            elapsed = time.perf_counter() - started_at
            labels = {
                "method": request.method,
                "route": route_label,
                "status_code": str(status_code),
            }
            http_requests_total.labels(**labels).inc()
            http_request_duration_seconds.labels(**labels).observe(elapsed)

    @app.get("/metrics", include_in_schema=False)
    def metrics() -> Response:
        return Response(content=generate_latest(registry), media_type=CONTENT_TYPE_LATEST)


def create_app(
    settings: Settings | None = None,
    *,
    environment_service: EnvironmentService | None = None,
) -> FastAPI:
    """Creates and configures the DevHub Automation API FastAPI application."""
    resolved = settings or get_settings()

    @asynccontextmanager
    async def lifespan(_app: FastAPI):
        Path(resolved.devhub_lock_dir).mkdir(parents=True, exist_ok=True)
        _log_event(
            "info",
            "server_started",
            resolved.service_name,
            port=resolved.automation_api_port,
            terraform_mode=resolved.terraform_mode,
        )
        try:
            yield
        finally:
            _log_event("info", "server_stopping", resolved.service_name)

    app = FastAPI(
        title="DevHub Automation API",
        description="Validated provisioning control plane for DevHub K3s environments.",
        version=resolved.service_version,
        lifespan=lifespan,
    )
    app.state.settings = resolved
    app.state.environment_service = environment_service or EnvironmentService(resolved)

    app.add_middleware(
        CORSMiddleware,
        allow_origins=resolved.allowed_origins,
        allow_methods=["GET", "POST", "DELETE"],
        allow_headers=["Authorization", "Content-Type", "X-DevHub-Owner"],
    )

    _configure_metrics(app)
    app.include_router(environments_router)

    @app.get("/health", tags=["operations"])
    def health() -> dict[str, Any]:
        return {
            "status": "ok",
            "service": resolved.service_name,
            "version": resolved.service_version,
            "terraformImage": resolved.terraform_image,
            "terraformMode": resolved.terraform_mode,
            "uptimeSeconds": int(time.monotonic() - START_TIME),
        }

    @app.get("/", tags=["operations"])
    def root() -> dict[str, Any]:
        return {
            "service": resolved.service_name,
            "version": resolved.service_version,
            "docsUrl": "/docs",
            "endpoints": ["/health", "/metrics", "/api/v1/environments", "/openapi.json"],
        }

    @app.get("/favicon.ico", include_in_schema=False)
    def favicon() -> Response:
        """Handles browser-tab favicon requests cleanly on the headless JSON API."""
        return Response(status_code=204)

    @app.exception_handler(404)
    async def not_found_handler(request: Request, exc: Exception) -> JSONResponse:
        return JSONResponse(
            status_code=404,
            content={
                "error": "Not Found",
                "detail": getattr(exc, "detail", "Not Found"),
                "path": request.url.path,
            },
        )

    @app.exception_handler(Exception)
    async def unhandled_exception_handler(_request: Request, exc: Exception) -> JSONResponse:
        _log_event("error", "unhandled_exception", resolved.service_name, message=str(exc))
        return JSONResponse(
            status_code=500,
            content={"error": "Internal Server Error"},
        )

    return app


app = create_app()


if __name__ == "__main__":
    cfg = get_settings()
    uvicorn.run(
        app,
        host=cfg.automation_api_host,
        port=cfg.automation_api_port,
    )

"""Baseline tests for Automation API config, health, metrics, and error handling."""

from __future__ import annotations

from pathlib import Path

from fastapi.testclient import TestClient

from app.config import Settings, get_settings
from app.main import create_app


def test_settings_load_defaults_and_env_overrides(monkeypatch, tmp_path: Path) -> None:
    lock_dir = tmp_path / "locks"
    monkeypatch.setenv("AUTOMATION_API_PORT", "8099")
    monkeypatch.setenv("TERRAFORM_IMAGE", "hashicorp/terraform:1.17.2")
    monkeypatch.setenv("TERRAFORM_MODE", "dry-run")
    monkeypatch.setenv("DEVHUB_LOCK_DIR", str(lock_dir))

    get_settings.cache_clear()
    settings = Settings(_env_file=None)
    assert settings.automation_api_port == 8099
    assert settings.terraform_image == "hashicorp/terraform:1.17.2"
    assert settings.terraform_mode == "dry-run"
    assert settings.devhub_lock_dir == str(lock_dir)


def test_health_returns_ok(tmp_path: Path) -> None:
    settings = Settings(_env_file=None, devhub_lock_dir=str(tmp_path / "locks"))
    with TestClient(create_app(settings)) as client:
        response = client.get("/health")

    assert response.status_code == 200
    body = response.json()
    assert body["status"] == "ok"
    assert body["service"] == "devhub-automation-api"
    assert body["terraformImage"] == "hashicorp/terraform:1.17.2"
    assert body["terraformMode"] == "dry-run"
    assert (tmp_path / "locks").is_dir()


def test_root_returns_metadata(tmp_path: Path) -> None:
    settings = Settings(_env_file=None, devhub_lock_dir=str(tmp_path / "locks"))
    with TestClient(create_app(settings)) as client:
        response = client.get("/")

    assert response.status_code == 200
    body = response.json()
    assert body["service"] == "devhub-automation-api"
    assert "/health" in body["endpoints"]


def test_metrics_exposes_prometheus_format(tmp_path: Path) -> None:
    settings = Settings(_env_file=None, devhub_lock_dir=str(tmp_path / "locks"))
    with TestClient(create_app(settings)) as client:
        client.get("/health")
        response = client.get("/metrics")

    assert response.status_code == 200
    assert "text/plain" in response.headers.get("content-type", "").lower()
    assert "http_requests_total" in response.text


def test_favicon_returns_no_content(tmp_path: Path) -> None:
    settings = Settings(_env_file=None, devhub_lock_dir=str(tmp_path / "locks"))
    with TestClient(create_app(settings)) as client:
        response = client.get("/favicon.ico")

    assert response.status_code == 204
    assert response.content == b""


def test_unknown_route_returns_404_json(tmp_path: Path) -> None:
    settings = Settings(_env_file=None, devhub_lock_dir=str(tmp_path / "locks"))
    with TestClient(create_app(settings)) as client:
        response = client.get("/does-not-exist")

    assert response.status_code == 404
    assert response.json()["error"] == "Not Found"

"""HTTP route integration tests for /api/v1/environments."""

from __future__ import annotations

from pathlib import Path

from fastapi.testclient import TestClient

from app.config import Settings
from app.main import create_app


def _make_client(tmp_path: Path) -> TestClient:
    settings = Settings(
        _env_file=None,
        terraform_mode="dry-run",
        devhub_lock_dir=str(tmp_path / "locks"),
        devhub_state_db=str(tmp_path / "state.db"),
    )
    return TestClient(create_app(settings))


def _payload(**overrides: object) -> dict[str, object]:
    body: dict[str, object] = {
        "application": "orders-api",
        "environment": "development",
        "resource_profile": "small",
        "owner": "group:default/backend-developers",
        "description": "Provision development workspace for orders-api",
    }
    body.update(overrides)
    return body


def test_provision_list_and_get_job_routes(tmp_path: Path) -> None:
    with _make_client(tmp_path) as client:
        create_res = client.post("/api/v1/environments", json=_payload())
        assert create_res.status_code == 202
        created = create_res.json()
        assert created["status"] == "succeeded"
        assert created["namespace"] == "orders-api-dev"
        assert created["resources"]["cpu_request"] == "100m"

        list_res = client.get("/api/v1/environments", params={"application": "orders-api"})
        assert list_res.status_code == 200
        assert list_res.json()["total"] == 1

        get_res = client.get(f"/api/v1/environments/{created['job_id']}")
        assert get_res.status_code == 200
        assert get_res.json()["job_id"] == created["job_id"]

        missing_res = client.get("/api/v1/environments/nonexistent-id")
        assert missing_res.status_code == 404
        assert "not found" in missing_res.json()["detail"].lower()


def test_post_rejects_reserved_names_extra_fields_and_header_mismatch(tmp_path: Path) -> None:
    with _make_client(tmp_path) as client:
        assert client.post("/api/v1/environments", json=_payload(application="civicpulse")).status_code == 422
        assert client.post("/api/v1/environments", json=_payload(environment="production")).status_code == 422
        assert (
            client.post(
                "/api/v1/environments",
                json=_payload(terraform_flags="-auto-approve"),
            ).status_code
            == 422
        )

        mismatch = client.post(
            "/api/v1/environments",
            json=_payload(),
            headers={"X-DevHub-Owner": "user:default/intruder"},
        )
        assert mismatch.status_code == 403


def test_post_returns_409_when_environment_lock_is_active(tmp_path: Path) -> None:
    settings = Settings(
        _env_file=None,
        terraform_mode="dry-run",
        devhub_lock_dir=str(tmp_path / "locks"),
        devhub_state_db=str(tmp_path / "state.db"),
    )
    app = create_app(settings)
    with TestClient(app) as client:
        with app.state.environment_service.lock_manager.acquire("orders-api-dev"):
            res = client.post("/api/v1/environments", json=_payload())
            assert res.status_code == 409


def test_delete_enforces_header_ownership_reserved_blocks_and_idempotency(tmp_path: Path) -> None:
    with _make_client(tmp_path) as client:
        assert client.post("/api/v1/environments", json=_payload()).status_code == 202

        no_hdr = client.delete("/api/v1/environments/orders-api/development")
        assert no_hdr.status_code == 401

        wrong_owner = client.delete(
            "/api/v1/environments/orders-api/development",
            headers={"X-DevHub-Owner": "user:default/other-dev"},
        )
        assert wrong_owner.status_code == 403

        reserved = client.delete(
            "/api/v1/environments/civicpulse/development",
            headers={"X-DevHub-Owner": "group:default/platform-team"},
        )
        assert reserved.status_code == 422

        deleted = client.delete(
            "/api/v1/environments/orders-api/development",
            headers={"X-DevHub-Owner": "group:default/backend-developers"},
        )
        assert deleted.status_code == 200
        assert deleted.json()["status"] == "deleted"

        again = client.delete(
            "/api/v1/environments/orders-api/development",
            headers={"X-DevHub-Owner": "group:default/backend-developers"},
        )
        assert again.status_code == 404

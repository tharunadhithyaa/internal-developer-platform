"""Concurrency, OpenAPI parity, sanitization, and multi-environment lifecycle tests."""

from __future__ import annotations

from concurrent.futures import ThreadPoolExecutor
from pathlib import Path
import re
import threading

from fastapi.testclient import TestClient
import yaml

from app.config import REPO_ROOT, Settings
from app.main import create_app
from app.security.guardrails import RESERVED_NAMES
from app.services.environment_service import EnvironmentService
from app.services.job_store import JobStore
from app.services.lock_manager import LockManager
from app.services.terraform_runner import ALLOWED_TF_VAR_KEYS, TerraformExecutionResult, TerraformRunner


def _make_settings(tmp_path: Path) -> Settings:
    return Settings(
        _env_file=None,
        terraform_mode="dry-run",
        devhub_lock_dir=str(tmp_path / "locks"),
        devhub_state_db=str(tmp_path / "state.db"),
    )


def test_openapi_matches_backstage_catalog_contract(tmp_path: Path) -> None:
    app = create_app(_make_settings(tmp_path))
    with TestClient(app) as client:
        openapi = client.get("/openapi.json").json()

    runtime_paths = set(openapi["paths"].keys())
    docs = list(yaml.safe_load_all((REPO_ROOT / "backstage/catalog/devhub-system.yaml").read_text(encoding="utf-8")))
    api_entity = next(d for d in docs if d and d.get("kind") == "API" and d["metadata"]["name"] == "devhub-automation-rest-api")
    catalog_spec = yaml.safe_load(api_entity["spec"]["definition"])
    catalog_paths = set(catalog_spec["paths"].keys())

    assert catalog_paths.issubset(runtime_paths)
    for path_key in catalog_paths:
        assert set(catalog_spec["paths"][path_key].keys()).issubset(set(openapi["paths"][path_key].keys()))


def test_reserved_names_match_week4_scaffolder_templates() -> None:
    for rel in (
        "templates/nodejs-template/template.yaml",
        "templates/python-template/template.yaml",
    ):
        tpl = yaml.safe_load((REPO_ROOT / rel).read_text(encoding="utf-8"))
        tpl_reserved = set(tpl["spec"]["parameters"][0]["properties"]["name"]["not"]["enum"])
        assert tpl_reserved == RESERVED_NAMES


def test_concurrent_requests_serialize_and_return_409_conflict(tmp_path: Path) -> None:
    entered = threading.Event()
    release = threading.Event()

    class BlockingRunner(TerraformRunner):
        def execute(self, action, tf_vars):  # type: ignore[override]
            entered.set()
            assert release.wait(timeout=5.0)
            return TerraformExecutionResult(
                succeeded=True,
                exit_code=0,
                command=["terraform", "apply"],
                output="[dry-run] synchronized test pass",
                mode="dry-run",
            )

    settings = _make_settings(tmp_path)
    service = EnvironmentService(
        settings,
        job_store=JobStore(settings.devhub_state_db),
        lock_manager=LockManager(settings.devhub_lock_dir),
        runner=BlockingRunner(settings),
    )
    app = create_app(settings, environment_service=service)

    payload = {
        "application": "orders-api",
        "environment": "development",
        "resource_profile": "small",
        "owner": "group:default/backend-developers",
    }

    with TestClient(app) as client:
        with ThreadPoolExecutor(max_workers=2) as pool:
            first_future = pool.submit(client.post, "/api/v1/environments", json=payload)
            assert entered.wait(timeout=3.0)
            second_res = client.post("/api/v1/environments", json=payload)
            release.set()
            first_res = first_future.result(timeout=5.0)

    assert first_res.status_code == 202
    assert second_res.status_code == 409


def test_multi_environment_isolation_and_list_filtering(tmp_path: Path) -> None:
    with TestClient(create_app(_make_settings(tmp_path))) as client:
        dev = client.post(
            "/api/v1/environments",
            json={
                "application": "orders-api",
                "environment": "development",
                "resource_profile": "small",
                "owner": "group:default/backend-developers",
            },
        )
        test_env = client.post(
            "/api/v1/environments",
            json={
                "application": "orders-api",
                "environment": "testing",
                "resource_profile": "medium",
                "owner": "group:default/backend-developers",
            },
        )
        assert dev.status_code == 202 and dev.json()["namespace"] == "orders-api-dev"
        assert test_env.status_code == 202 and test_env.json()["namespace"] == "orders-api-testing"

        filtered = client.get("/api/v1/environments", params={"application": "orders-api", "environment": "testing"})
        assert filtered.status_code == 200
        assert filtered.json()["total"] == 1
        assert filtered.json()["items"][0]["namespace"] == "orders-api-testing"

        # Invalid query filters are rejected cleanly with 422
        assert client.get("/api/v1/environments", params={"application": "civicpulse"}).status_code == 422
        assert client.get("/api/v1/environments", params={"environment": "production"}).status_code == 422

        # Deleting testing leaves development active
        del_test = client.delete(
            "/api/v1/environments/orders-api/testing",
            headers={"X-DevHub-Owner": "group:default/backend-developers"},
        )
        assert del_test.status_code == 200
        del_dev = client.delete(
            "/api/v1/environments/orders-api/development",
            headers={"X-DevHub-Owner": "group:default/backend-developers"},
        )
        assert del_dev.status_code == 200


def test_unhandled_exceptions_and_public_endpoints_do_not_leak_secrets(tmp_path: Path) -> None:
    app = create_app(_make_settings(tmp_path))

    @app.get("/_boom_test")
    def _boom() -> None:
        raise RuntimeError("secret-internal-stack-token")

    with TestClient(app, raise_server_exceptions=False) as client:
        boom_res = client.get("/_boom_test")
        assert boom_res.status_code == 500
        assert boom_res.json() == {"error": "Internal Server Error"}
        assert "secret-internal-stack-token" not in boom_res.text

        for ep in ("/", "/health", "/metrics", "/openapi.json"):
            text = client.get(ep).text
            for sensitive in ("POSTGRES_PASSWORD", "GITHUB_TOKEN", "AUTH_GITHUB_CLIENT_SECRET"):
                assert sensitive not in text


def test_terraform_var_keys_match_hcl_environments() -> None:
    expected_keys = set(ALLOWED_TF_VAR_KEYS)
    for env in ("development", "testing"):
        variables_tf = (REPO_ROOT / "terraform" / "environments" / env / "variables.tf").read_text(encoding="utf-8")
        declared_vars = set(re.findall(r'^variable\s+"([^"]+)"\s+\{', variables_tf, flags=re.MULTILINE))
        assert declared_vars == expected_keys

"""Unit tests for LockManager, JobStore, TerraformRunner, and EnvironmentService."""

from __future__ import annotations

from pathlib import Path
import subprocess

import pytest

from app.config import Settings
from app.schemas.environments import EnvironmentProvisionRequest
from app.services.environment_service import EnvironmentNotFoundError, EnvironmentService
from app.services.job_store import JobStore
from app.services.lock_manager import EnvironmentLockedError, LockManager
from app.services.terraform_runner import TerraformRunner


def _make_settings(tmp_path: Path, *, mode: str = "dry-run") -> Settings:
    return Settings(
        _env_file=None,
        terraform_mode=mode,  # type: ignore[arg-type]
        devhub_lock_dir=str(tmp_path / "locks"),
        devhub_state_db=str(tmp_path / "state.db"),
    )


def _sample_request(**overrides: object) -> EnvironmentProvisionRequest:
    data: dict[str, object] = {
        "application": "orders-api",
        "environment": "development",
        "resource_profile": "small",
        "owner": "group:default/backend-developers",
        "description": "Development environment for orders-api",
    }
    data.update(overrides)
    return EnvironmentProvisionRequest.model_validate(data)


def test_lock_manager_blocks_concurrent_key_and_releases(tmp_path: Path) -> None:
    mgr = LockManager(tmp_path / "locks")
    with mgr.acquire("orders-api-dev"):
        with pytest.raises(EnvironmentLockedError):
            with mgr.acquire("orders-api-dev"):
                pass
        with mgr.acquire("billing-api-dev"):
            pass

    # Lock must be cleanly re-acquirable after exiting context manager
    with mgr.acquire("orders-api-dev"):
        pass


def test_terraform_runner_dry_run_and_docker_command(tmp_path: Path) -> None:
    req = _sample_request()
    tf_vars = req.to_terraform_vars()

    dry_runner = TerraformRunner(_make_settings(tmp_path, mode="dry-run"))
    res = dry_runner.execute("provision", tf_vars)
    assert res.succeeded is True
    assert res.mode == "dry-run"
    assert "orders-api-dev" in res.output

    # Docker mode requires .tf files to exist before spawning container
    tf_root = tmp_path / "terraform"
    env_dir = tf_root / "environments" / "development"
    env_dir.mkdir(parents=True)

    real_settings = _make_settings(tmp_path, mode="docker")
    unready_runner = TerraformRunner(real_settings, terraform_root=tf_root)
    with pytest.raises(RuntimeError, match="No .tf modules found"):
        unready_runner.execute("provision", tf_vars)

    # Once .tf modules exist, Docker runner uses non-root hashicorp/terraform:1.17.2 with allowlisted -var flags
    (env_dir / "main.tf").write_text("# placeholder tf", encoding="utf-8")
    recorded_cmds: list[list[str]] = []

    def fake_exec(cmd: list[str]) -> subprocess.CompletedProcess[str]:
        recorded_cmds.append(cmd)
        return subprocess.CompletedProcess(args=cmd, returncode=0, stdout="Apply complete!", stderr="")

    docker_runner = TerraformRunner(real_settings, terraform_root=tf_root, executor=fake_exec)
    docker_res = docker_runner.execute("provision", tf_vars)
    assert docker_res.succeeded is True
    assert docker_res.mode == "docker"
    assert len(recorded_cmds) == 2
    assert recorded_cmds[0][0:3] == ["docker", "run", "--rm"]
    assert "hashicorp/terraform:1.17.2" in recorded_cmds[1]
    assert "--security-opt" in recorded_cmds[1]
    assert "apply" in recorded_cmds[1]
    assert "application=orders-api" in recorded_cmds[1]


def test_environment_service_lifecycle_and_ownership_guardrails(tmp_path: Path) -> None:
    settings = _make_settings(tmp_path, mode="dry-run")
    service = EnvironmentService(settings)

    job = service.provision_environment(_sample_request())
    assert job.action == "provision"
    assert job.status == "succeeded"
    assert job.namespace == "orders-api-dev"

    listed = service.list_jobs(application="orders-api")
    assert listed.total == 1
    assert listed.items[0].job_id == job.job_id

    # Wrong owner cannot destroy
    with pytest.raises(PermissionError):
        service.destroy_environment(
            application="orders-api",
            environment="development",
            actor_owner="user:default/intruder",
        )

    # Protected namespace cannot even be queried cleanly for deletion
    with pytest.raises(ValueError):
        service.destroy_environment(
            application="civicpulse",
            environment="development",
            actor_owner="group:default/platform-team",
        )

    # Rightful owner succeeds, leaving environment deleted
    destroyed = service.destroy_environment(
        application="orders-api",
        environment="development",
        actor_owner="group:default/backend-developers",
    )
    assert destroyed.action == "destroy"
    assert destroyed.status == "deleted"

    # Second destroy fails cleanly because environment is no longer active
    with pytest.raises(EnvironmentNotFoundError):
        service.destroy_environment(
            application="orders-api",
            environment="development",
            actor_owner="group:default/backend-developers",
        )

    history = service.list_jobs(application="orders-api")
    assert history.total == 2


def test_environment_service_marks_failed_job_on_runner_error(tmp_path: Path) -> None:
    settings = _make_settings(tmp_path, mode="docker")
    tf_root = tmp_path / "terraform"
    env_dir = tf_root / "environments" / "development"
    env_dir.mkdir(parents=True)
    (env_dir / "main.tf").write_text("# test", encoding="utf-8")

    def failing_exec(cmd: list[str]) -> subprocess.CompletedProcess[str]:
        return subprocess.CompletedProcess(args=cmd, returncode=1, stdout="", stderr="simulated init error")

    store = JobStore(settings.devhub_state_db)
    runner = TerraformRunner(settings, terraform_root=tf_root, executor=failing_exec)
    service = EnvironmentService(settings, job_store=store, runner=runner)

    job = service.provision_environment(_sample_request())
    assert job.status == "failed"
    assert "simulated init error" in job.message
    stored_env = store.get_environment("orders-api-dev")
    assert stored_env is not None and stored_env.status == "failed"

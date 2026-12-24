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


def _make_settings(
    tmp_path: Path,
    *,
    mode: str = "dry-run",
    kubeconfig: str = "",
) -> Settings:
    return Settings(
        _env_file=None,
        terraform_mode=mode,  # type: ignore[arg-type]
        devhub_lock_dir=str(tmp_path / "locks"),
        devhub_state_db=str(tmp_path / "state.db"),
        devhub_terraform_state_dir=str(tmp_path / "tf-state"),
        devhub_kubeconfig=kubeconfig,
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
    assert f"{tf_root.resolve()}:/workspace:rw" in recorded_cmds[0]
    assert "/workspace/environments/development" in recorded_cmds[0]
    assert "TF_DATA_DIR=/state/.terraform/development" in recorded_cmds[0]
    assert "hashicorp/terraform:1.17.2" in recorded_cmds[1]
    assert "--security-opt" in recorded_cmds[1]
    assert "apply" in recorded_cmds[1]
    assert "-state=/state/orders-api-dev.tfstate" in recorded_cmds[1]
    assert "application=orders-api" in recorded_cmds[1]


def test_docker_runner_mounts_kubeconfig_ro_and_isolates_state_per_namespace(tmp_path: Path) -> None:
    tf_root = tmp_path / "terraform"
    for env in ("development", "testing"):
        env_dir = tf_root / "environments" / env
        env_dir.mkdir(parents=True)
        (env_dir / "main.tf").write_text("# env", encoding="utf-8")

    kubeconfig_file = tmp_path / "direct.kubeconfig"
    kubeconfig_file.write_text(
        "apiVersion: v1\nkind: Config\nclusters:\n  - name: k3s\n    cluster:\n      server: https://10.43.0.1:6443\n",
        encoding="utf-8",
    )

    recorded_cmds: list[list[str]] = []

    def fake_exec(cmd: list[str]) -> subprocess.CompletedProcess[str]:
        recorded_cmds.append(cmd)
        return subprocess.CompletedProcess(args=cmd, returncode=0, stdout="ok", stderr="")

    settings = _make_settings(tmp_path, mode="docker", kubeconfig=str(kubeconfig_file))
    runner = TerraformRunner(settings, terraform_root=tf_root, executor=fake_exec)

    dev_vars = _sample_request(application="orders-api", environment="development").to_terraform_vars()
    test_vars = _sample_request(application="billing-api", environment="testing").to_terraform_vars()

    assert runner.execute("provision", dev_vars).succeeded is True
    assert runner.execute("destroy", test_vars).succeeded is True

    dev_apply = recorded_cmds[1]
    test_destroy = recorded_cmds[3]

    assert f"{kubeconfig_file.resolve()}:/kubeconfig/config:ro" in dev_apply
    assert "KUBE_CONFIG_PATH=/kubeconfig/config" in dev_apply
    assert "KUBECONFIG=/kubeconfig/config" in dev_apply
    assert "--add-host" not in dev_apply
    assert "-state=/state/orders-api-dev.tfstate" in dev_apply
    assert "/workspace/environments/development" in dev_apply

    assert "destroy" in test_destroy
    assert "-state=/state/billing-api-testing.tfstate" in test_destroy
    assert "/workspace/environments/testing" in test_destroy
    assert "TF_DATA_DIR=/state/.terraform/testing" in test_destroy


def test_docker_runner_loopback_kubeconfig_bridge_and_cleanup_on_error(tmp_path: Path) -> None:
    tf_root = tmp_path / "terraform"
    env_dir = tf_root / "environments" / "development"
    env_dir.mkdir(parents=True)
    (env_dir / "main.tf").write_text("# env", encoding="utf-8")

    kubeconfig_file = tmp_path / "loopback.kubeconfig"
    kubeconfig_file.write_text(
        "apiVersion: v1\nkind: Config\nclusters:\n  - name: devhub-k3s\n    cluster:\n      certificate-authority-data: Q0E=\n      server: https://127.0.0.1:6443\nusers:\n  - name: devhub-provisioner\n    user:\n      token: dummy-token\n",
        encoding="utf-8",
    )

    seen_mounted_kubeconfig: dict[str, str] = {}

    def failing_after_inspect_exec(cmd: list[str]) -> subprocess.CompletedProcess[str]:
        assert "--add-host" in cmd and "kubernetes:host-gateway" in cmd
        mount_arg = next(arg for arg in cmd if arg.endswith(":/kubeconfig/config:ro"))
        mounted_path = Path(mount_arg.split(":/kubeconfig/config:ro", 1)[0])
        seen_mounted_kubeconfig["path"] = str(mounted_path)
        seen_mounted_kubeconfig["content"] = mounted_path.read_text(encoding="utf-8")
        raise RuntimeError("simulated docker failure")

    settings = _make_settings(tmp_path, mode="docker", kubeconfig=str(kubeconfig_file))
    runner = TerraformRunner(settings, terraform_root=tf_root, executor=failing_after_inspect_exec)
    tf_vars = _sample_request().to_terraform_vars()

    with pytest.raises(RuntimeError, match="simulated docker failure"):
        runner.execute("provision", tf_vars)

    assert "https://kubernetes:" in seen_mounted_kubeconfig["content"]
    assert "127.0.0.1:6443" not in seen_mounted_kubeconfig["content"]
    assert not Path(seen_mounted_kubeconfig["path"]).exists()


def test_docker_runner_kubeconfig_validation_rejects_missing_or_malformed(tmp_path: Path) -> None:
    tf_root = tmp_path / "terraform"
    env_dir = tf_root / "environments" / "development"
    env_dir.mkdir(parents=True)
    (env_dir / "main.tf").write_text("# env", encoding="utf-8")

    called = False

    def should_not_run(cmd: list[str]) -> subprocess.CompletedProcess[str]:
        nonlocal called
        called = True
        return subprocess.CompletedProcess(args=cmd, returncode=0)

    missing_cfg = _make_settings(tmp_path, mode="docker", kubeconfig=str(tmp_path / "does-not-exist.kubeconfig"))
    tf_vars = _sample_request().to_terraform_vars()
    with pytest.raises(RuntimeError, match="DEVHUB_KUBECONFIG not found"):
        TerraformRunner(missing_cfg, terraform_root=tf_root, executor=should_not_run).execute("provision", tf_vars)

    bad_file = tmp_path / "bad.kubeconfig"
    bad_file.write_text("just: [unclosed", encoding="utf-8")
    bad_cfg = _make_settings(tmp_path, mode="docker", kubeconfig=str(bad_file))
    with pytest.raises(RuntimeError, match="Invalid YAML in DEVHUB_KUBECONFIG"):
        TerraformRunner(bad_cfg, terraform_root=tf_root, executor=should_not_run).execute("provision", tf_vars)

    assert called is False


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

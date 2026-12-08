"""Containerized Terraform runner supporting safe dry-run and Docker execution."""

from __future__ import annotations

from dataclasses import dataclass
import os
from pathlib import Path
import subprocess
from typing import Callable, Literal

from app.config import REPO_ROOT, Settings
from app.schemas.environments import JobAction

ALLOWED_TF_VAR_KEYS = (
    "application",
    "environment",
    "namespace",
    "owner",
    "resource_profile",
    "cpu_request",
    "memory_request",
    "cpu_limit",
    "memory_limit",
    "max_pods",
)

CommandExecutor = Callable[[list[str]], subprocess.CompletedProcess[str]]


@dataclass(frozen=True)
class TerraformExecutionResult:
    """Structured outcome returned by TerraformRunner."""

    succeeded: bool
    exit_code: int
    command: list[str]
    output: str
    mode: Literal["dry-run", "docker"]


def _default_executor(command: list[str]) -> subprocess.CompletedProcess[str]:
    return subprocess.run(
        command,
        shell=False,
        capture_output=True,
        text=True,
        timeout=300,
        check=False,
    )


class TerraformRunner:
    """Executes Terraform lifecycle commands via dry-run or ephemeral non-root Docker."""

    def __init__(
        self,
        settings: Settings,
        *,
        terraform_root: Path | None = None,
        executor: CommandExecutor | None = None,
    ) -> None:
        self._settings = settings
        self._terraform_root = terraform_root or (REPO_ROOT / "terraform")
        self._executor = executor or _default_executor

    def _var_args(self, tf_vars: dict[str, str | int]) -> list[str]:
        args: list[str] = []
        for key in ALLOWED_TF_VAR_KEYS:
            if key not in tf_vars:
                raise ValueError(f"Missing required Terraform variable '{key}'")
            args.extend(["-var", f"{key}={tf_vars[key]}"])
        return args

    def _user_flag(self) -> str:
        getuid = getattr(os, "getuid", None)
        getgid = getattr(os, "getgid", None)
        if callable(getuid) and callable(getgid):
            return f"{getuid()}:{getgid()}"
        return "1000:1000"

    def _docker_base_cmd(self, work_dir: Path) -> list[str]:
        return [
            "docker",
            "run",
            "--rm",
            "--user",
            self._user_flag(),
            "--security-opt",
            "no-new-privileges",
            "-v",
            f"{work_dir.resolve()}:/workspace:rw",
            "-w",
            "/workspace",
            self._settings.terraform_image,
        ]

    def build_docker_command(
        self,
        action: JobAction,
        work_dir: Path,
        tf_vars: dict[str, str | int],
    ) -> list[str]:
        """Builds a strict non-shell argv list running hashicorp/terraform:1.17.2 as non-root."""
        subcommand = "apply" if action == "provision" else "destroy"
        return [
            *self._docker_base_cmd(work_dir),
            subcommand,
            "-input=false",
            "-no-color",
            "-auto-approve",
            *self._var_args(tf_vars),
        ]

    def execute(
        self,
        action: JobAction,
        tf_vars: dict[str, str | int],
    ) -> TerraformExecutionResult:
        """Executes Terraform apply/destroy in dry-run mode or Dockerized runner mode."""
        namespace = str(tf_vars["namespace"])
        environment = str(tf_vars["environment"])
        work_dir = self._terraform_root / "environments" / environment

        if self._settings.terraform_mode == "dry-run":
            self._var_args(tf_vars)
            verb = "apply" if action == "provision" else "destroy"
            return TerraformExecutionResult(
                succeeded=True,
                exit_code=0,
                command=["terraform", verb, "-input=false", f"(dry-run:{self._settings.terraform_image})"],
                output=(
                    f"[dry-run] Validated {verb} for namespace '{namespace}' "
                    f"(profile={tf_vars['resource_profile']}, image={self._settings.terraform_image})"
                ),
                mode="dry-run",
            )

        if not work_dir.is_dir() or not any(work_dir.glob("*.tf")):
            raise RuntimeError(
                f"No .tf modules found in '{work_dir}'; run with TERRAFORM_MODE=dry-run until Week 6 HCL modules are added"
            )

        init_cmd = [*self._docker_base_cmd(work_dir), "init", "-input=false", "-no-color"]
        init_proc = self._executor(init_cmd)
        if init_proc.returncode != 0:
            return TerraformExecutionResult(
                succeeded=False,
                exit_code=init_proc.returncode,
                command=init_cmd,
                output=(init_proc.stderr or init_proc.stdout or "terraform init failed").strip(),
                mode="docker",
            )

        run_cmd = self.build_docker_command(action, work_dir, tf_vars)
        run_proc = self._executor(run_cmd)
        combined = "\n".join(part for part in (run_proc.stdout, run_proc.stderr) if part).strip()
        return TerraformExecutionResult(
            succeeded=run_proc.returncode == 0,
            exit_code=run_proc.returncode,
            command=run_cmd,
            output=combined or f"terraform exited with code {run_proc.returncode}",
            mode="docker",
        )

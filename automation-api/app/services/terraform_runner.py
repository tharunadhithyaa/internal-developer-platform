"""Containerized Terraform runner supporting safe dry-run and Docker execution."""

from __future__ import annotations

from contextlib import contextmanager
from dataclasses import dataclass
import os
from pathlib import Path
import select
import socket
import socketserver
import subprocess
import tempfile
import threading
from typing import Callable, Iterator, Literal
from urllib.parse import urlparse, urlunparse

import yaml

from app.config import REPO_ROOT, Settings
from app.schemas.environments import JobAction
from app.security.guardrails import validate_application_name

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


class _LoopbackRelayServer(socketserver.ThreadingMixIn, socketserver.TCPServer):
    allow_reuse_address = True
    daemon_threads = True

    def __init__(self, target_host: str, target_port: int) -> None:
        self.target_host = target_host
        self.target_port = target_port
        super().__init__(("127.0.0.1", 0), _LoopbackRelayHandler)


class _LoopbackRelayHandler(socketserver.BaseRequestHandler):
    def handle(self) -> None:
        server: _LoopbackRelayServer = self.server  # type: ignore[assignment]
        try:
            with socket.create_connection((server.target_host, server.target_port), timeout=10) as upstream:
                sockets = [self.request, upstream]
                while True:
                    readable, _, _ = select.select(sockets, [], [], 30.0)
                    if not readable:
                        continue
                    for sock in readable:
                        data = sock.recv(65536)
                        if not data:
                            return
                        peer = upstream if sock is self.request else self.request
                        peer.sendall(data)
        except OSError:
            return


@contextmanager
def _loopback_tcp_relay(target_host: str, target_port: int) -> Iterator[int]:
    """Starts an ephemeral IPv4 127.0.0.1 TCP relay so Docker Desktop containers can reach WSL2 K3s."""
    relay = _LoopbackRelayServer(target_host, target_port)
    thread = threading.Thread(target=relay.serve_forever, daemon=True)
    thread.start()
    try:
        yield int(relay.server_address[1])
    finally:
        relay.shutdown()
        relay.server_close()
        thread.join(timeout=2.0)


def _rewrite_kubeconfig_server(raw_kubeconfig: str, new_port: int) -> str:
    data = yaml.safe_load(raw_kubeconfig)
    if not isinstance(data, dict):
        raise RuntimeError("Invalid DEVHUB_KUBECONFIG YAML structure")
    for entry in data.get("clusters", []) or []:
        cluster = entry.get("cluster") if isinstance(entry, dict) else None
        if isinstance(cluster, dict) and isinstance(cluster.get("server"), str):
            parsed = urlparse(cluster["server"])
            # Preserve TLS SNI & CA check using K3s's built-in 'kubernetes' SAN.
            scheme = parsed.scheme or "https"
            cluster["server"] = urlunparse((scheme, f"kubernetes:{new_port}", parsed.path, "", "", ""))
    return yaml.safe_dump(data, sort_keys=False)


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

    def _safe_namespace(self, tf_vars: dict[str, str | int]) -> str:
        namespace = str(tf_vars.get("namespace", ""))
        if not namespace or "/" in namespace or "\\" in namespace or ".." in namespace:
            raise ValueError(f"Invalid Terraform namespace '{namespace}'")
        validate_application_name(str(tf_vars.get("application", "")))
        return namespace

    def _user_flag(self) -> str:
        getuid = getattr(os, "getuid", None)
        getgid = getattr(os, "getgid", None)
        if callable(getuid) and callable(getgid):
            return f"{getuid()}:{getgid()}"
        return "1000:1000"

    def _state_dir(self) -> Path:
        path = Path(self._settings.devhub_terraform_state_dir)
        path.mkdir(parents=True, exist_ok=True)
        return path

    def _resolve_kubeconfig_path(self) -> Path | None:
        configured = self._settings.devhub_kubeconfig.strip()
        if configured:
            path = Path(configured).expanduser()
            if not path.is_file():
                raise RuntimeError(f"Configured DEVHUB_KUBECONFIG not found or not a file: '{path}'")
            return path
        if self._terraform_root.resolve() == (REPO_ROOT / "terraform").resolve():
            default_path = REPO_ROOT / "devhub-provisioner.kubeconfig"
            if default_path.is_file():
                return default_path
        return None

    @contextmanager
    def _kubeconfig_session(self) -> Iterator[tuple[Path | None, bool]]:
        kubeconfig_path = self._resolve_kubeconfig_path()
        if kubeconfig_path is None:
            yield None, False
            return

        raw_text = kubeconfig_path.read_text(encoding="utf-8")
        try:
            parsed_yaml = yaml.safe_load(raw_text)
        except yaml.YAMLError as exc:
            raise RuntimeError(f"Invalid YAML in DEVHUB_KUBECONFIG '{kubeconfig_path}': {exc}") from exc

        if not isinstance(parsed_yaml, dict) or not parsed_yaml.get("clusters"):
            raise RuntimeError(f"DEVHUB_KUBECONFIG '{kubeconfig_path}' is missing valid 'clusters' entries")

        server_url = ""
        first_cluster = parsed_yaml["clusters"][0]
        if isinstance(first_cluster, dict) and isinstance(first_cluster.get("cluster"), dict):
            server_url = str(first_cluster["cluster"].get("server", ""))
        parsed_url = urlparse(server_url)
        hostname = (parsed_url.hostname or "").lower()
        is_loopback = hostname in {"127.0.0.1", "localhost", "::1"}

        if not (is_loopback and self._settings.terraform_docker_host_bridge):
            yield kubeconfig_path.resolve(), False
            return

        target_host = "127.0.0.1" if hostname == "localhost" else (parsed_url.hostname or "127.0.0.1")
        target_port = parsed_url.port or 6443
        with _loopback_tcp_relay(target_host, target_port) as relay_port:
            with tempfile.TemporaryDirectory(prefix="devhub-kcfg-") as tmp_dir:
                rewritten = Path(tmp_dir) / "config"
                rewritten.write_text(_rewrite_kubeconfig_server(raw_text, relay_port), encoding="utf-8")
                os.chmod(rewritten, 0o600)
                yield rewritten.resolve(), True

    def _container_workdir(self, work_dir: Path) -> str:
        rel = work_dir.resolve().relative_to(self._terraform_root.resolve())
        return f"/workspace/{rel.as_posix()}"

    def _docker_base_cmd(
        self,
        work_dir: Path,
        environment: str,
        *,
        kubeconfig_path: Path | None = None,
        k8s_host_gateway: bool = False,
    ) -> list[str]:
        state_dir = self._state_dir().resolve()
        cmd = [
            "docker",
            "run",
            "--rm",
            "--user",
            self._user_flag(),
            "--security-opt",
            "no-new-privileges",
            "-e",
            f"TF_DATA_DIR=/state/.terraform/{environment}",
            "-e",
            "HOME=/state",
            "-v",
            f"{self._terraform_root.resolve()}:/workspace:rw",
            "-v",
            f"{state_dir}:/state:rw",
            "-w",
            self._container_workdir(work_dir),
        ]
        if kubeconfig_path is not None:
            cmd.extend(
                [
                    "-v",
                    f"{kubeconfig_path.resolve()}:/kubeconfig/config:ro",
                    "-e",
                    "KUBE_CONFIG_PATH=/kubeconfig/config",
                    "-e",
                    "KUBECONFIG=/kubeconfig/config",
                ]
            )
        if k8s_host_gateway:
            cmd.extend(["--add-host", "kubernetes:host-gateway"])
        cmd.append(self._settings.terraform_image)
        return cmd

    def build_docker_command(
        self,
        action: JobAction,
        work_dir: Path,
        tf_vars: dict[str, str | int],
        *,
        kubeconfig_path: Path | None = None,
        k8s_host_gateway: bool = False,
    ) -> list[str]:
        """Builds a strict non-shell argv list running hashicorp/terraform:1.17.2 as non-root."""
        subcommand = "apply" if action == "provision" else "destroy"
        namespace = self._safe_namespace(tf_vars)
        environment = str(tf_vars["environment"])
        return [
            *self._docker_base_cmd(
                work_dir,
                environment,
                kubeconfig_path=kubeconfig_path,
                k8s_host_gateway=k8s_host_gateway,
            ),
            subcommand,
            "-input=false",
            "-no-color",
            "-auto-approve",
            f"-state=/state/{namespace}.tfstate",
            *self._var_args(tf_vars),
        ]

    def execute(
        self,
        action: JobAction,
        tf_vars: dict[str, str | int],
    ) -> TerraformExecutionResult:
        """Executes Terraform apply/destroy in dry-run mode or Dockerized runner mode."""
        namespace = self._safe_namespace(tf_vars)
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

        with self._kubeconfig_session() as (mounted_kubeconfig, k8s_host_gateway):
            init_cmd = [
                *self._docker_base_cmd(
                    work_dir,
                    environment,
                    kubeconfig_path=mounted_kubeconfig,
                    k8s_host_gateway=k8s_host_gateway,
                ),
                "init",
                "-input=false",
                "-no-color",
            ]
            init_proc = self._executor(init_cmd)
            if init_proc.returncode != 0:
                return TerraformExecutionResult(
                    succeeded=False,
                    exit_code=init_proc.returncode,
                    command=init_cmd,
                    output=(init_proc.stderr or init_proc.stdout or "terraform init failed").strip(),
                    mode="docker",
                )

            run_cmd = self.build_docker_command(
                action,
                work_dir,
                tf_vars,
                kubeconfig_path=mounted_kubeconfig,
                k8s_host_gateway=k8s_host_gateway,
            )
            run_proc = self._executor(run_cmd)
            combined = "\n".join(part for part in (run_proc.stdout, run_proc.stderr) if part).strip()
            return TerraformExecutionResult(
                succeeded=run_proc.returncode == 0,
                exit_code=run_proc.returncode,
                command=run_cmd,
                output=combined or f"terraform exited with code {run_proc.returncode}",
                mode="docker",
            )

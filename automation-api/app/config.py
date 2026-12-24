"""Runtime configuration for the DevHub Automation API."""

from __future__ import annotations

from functools import lru_cache
from pathlib import Path
import tempfile
from typing import Literal

from pydantic import Field
from pydantic_settings import BaseSettings, SettingsConfigDict

REPO_ROOT = Path(__file__).resolve().parents[2]
AUTOMATION_API_ROOT = Path(__file__).resolve().parents[1]


def _default_lock_dir() -> str:
    return str(Path(tempfile.gettempdir()) / "devhub-locks")


def _default_state_db() -> str:
    return str(Path(tempfile.gettempdir()) / "devhub-automation-state.db")


def _default_tf_state_dir() -> str:
    return str(Path(tempfile.gettempdir()) / "devhub-tf-state")


class Settings(BaseSettings):
    """Typed non-secret configuration loaded from environment or repo `.env`."""

    model_config = SettingsConfigDict(
        env_file=str(REPO_ROOT / ".env"),
        env_file_encoding="utf-8",
        extra="ignore",
    )

    service_name: str = "devhub-automation-api"
    service_version: str = "0.1.0"
    automation_api_host: str = Field(default="127.0.0.1")
    automation_api_port: int = Field(default=8000, ge=1024, le=65535)
    terraform_image: str = Field(default="hashicorp/terraform:1.17.2")
    terraform_mode: Literal["dry-run", "docker"] = Field(default="dry-run")
    devhub_lock_dir: str = Field(default_factory=_default_lock_dir)
    devhub_state_db: str = Field(default_factory=_default_state_db)
    devhub_terraform_state_dir: str = Field(default_factory=_default_tf_state_dir)
    devhub_kubeconfig: str = Field(default="")
    terraform_docker_host_bridge: bool = Field(default=True)
    allowed_origins: list[str] = Field(default_factory=lambda: ["http://localhost:3000"])


@lru_cache(maxsize=1)
def get_settings() -> Settings:
    """Returns cached Automation API settings."""
    return Settings()

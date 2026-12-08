"""Validated environment provisioning schemas and Terraform variable mapping."""

from __future__ import annotations

from typing import Literal

from pydantic import BaseModel, ConfigDict, Field, field_validator

from app.security.guardrails import (
    RESOURCE_PROFILES,
    compute_namespace,
    validate_application_name,
    validate_owner_ref,
)

EnvironmentName = Literal["development", "testing"]
ResourceProfileName = Literal["small", "medium", "large"]
JobAction = Literal["provision", "destroy"]
JobStatus = Literal["queued", "running", "succeeded", "failed", "deleted"]


class ResourceLimitsSummary(BaseModel):
    """Fixed Kubernetes quota bounds associated with the selected profile."""

    cpu_request: str
    memory_request: str
    cpu_limit: str
    memory_limit: str
    max_pods: int


class EnvironmentProvisionRequest(BaseModel):
    """Strictly validated provisioning request (rejects unknown fields)."""

    model_config = ConfigDict(extra="forbid")

    application: str = Field(
        ...,
        description="Lowercase DNS label (3-30 chars). Reserved cluster/platform names rejected.",
    )
    environment: EnvironmentName = Field(
        default="development",
        description="Allowed sandbox environments only (production is blocked).",
    )
    resource_profile: ResourceProfileName = Field(
        default="small",
        description="Predefined quota profile mapped to fixed CPU/memory/pod limits.",
    )
    owner: str = Field(
        ...,
        description="Backstage Group or User entity reference owning this environment.",
    )
    description: str = Field(
        default="DevHub managed Kubernetes environment",
        min_length=10,
        max_length=200,
    )

    @field_validator("application")
    @classmethod
    def check_application_name(cls, value: str) -> str:
        return validate_application_name(value)

    @field_validator("owner")
    @classmethod
    def check_owner_ref(cls, value: str) -> str:
        return validate_owner_ref(value)

    @field_validator("description")
    @classmethod
    def check_description_non_blank(cls, value: str) -> str:
        if not value.strip():
            raise ValueError("description must contain non-whitespace characters")
        return value

    def target_namespace(self) -> str:
        """Returns the isolated target K3s namespace (<application>-dev|-testing)."""
        return compute_namespace(self.application, self.environment)

    def profile_summary(self) -> ResourceLimitsSummary:
        """Returns fixed resource quota metadata for the selected profile."""
        spec = RESOURCE_PROFILES[self.resource_profile]
        return ResourceLimitsSummary(
            cpu_request=spec.cpu_request,
            memory_request=spec.memory_request,
            cpu_limit=spec.cpu_limit,
            memory_limit=spec.memory_limit,
            max_pods=spec.max_pods,
        )

    def to_terraform_vars(self) -> dict[str, str | int]:
        """Produces an allowlisted dictionary of Terraform variables (zero raw CLI flags)."""
        spec = RESOURCE_PROFILES[self.resource_profile]
        return {
            "application": self.application,
            "environment": self.environment,
            "namespace": self.target_namespace(),
            "owner": self.owner,
            "resource_profile": self.resource_profile,
            "cpu_request": spec.cpu_request,
            "memory_request": spec.memory_request,
            "cpu_limit": spec.cpu_limit,
            "memory_limit": spec.memory_limit,
            "max_pods": spec.max_pods,
        }


class EnvironmentJobRecord(BaseModel):
    """Persisted audit record for a provisioning or teardown job."""

    job_id: str
    action: JobAction
    status: JobStatus
    application: str
    environment: EnvironmentName
    namespace: str
    resource_profile: ResourceProfileName
    owner: str
    terraform_mode: Literal["dry-run", "docker"]
    resources: ResourceLimitsSummary
    created_at: str
    updated_at: str
    message: str


class EnvironmentListResponse(BaseModel):
    """Paginated/audit listing response for DevHub environments."""

    items: list[EnvironmentJobRecord]
    total: int

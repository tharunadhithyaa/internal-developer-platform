"""High-level environment provisioning and teardown orchestration service."""

from __future__ import annotations

from app.config import Settings
from app.schemas.environments import (
    EnvironmentJobRecord,
    EnvironmentListResponse,
    EnvironmentProvisionRequest,
    ResourceLimitsSummary,
)
from app.security.guardrails import (
    RESOURCE_PROFILES,
    compute_namespace,
    verify_delete_authorized,
)
from app.services.job_store import JobStore
from app.services.lock_manager import LockManager
from app.services.terraform_runner import TerraformRunner


class EnvironmentNotFoundError(LookupError):
    """Raised when an active environment does not exist for teardown."""


class EnvironmentService:
    """Coordinates locking, audit storage, ownership verification, and Terraform runs."""

    def __init__(
        self,
        settings: Settings,
        *,
        job_store: JobStore | None = None,
        lock_manager: LockManager | None = None,
        runner: TerraformRunner | None = None,
    ) -> None:
        self._settings = settings
        self.job_store = job_store or JobStore(settings.devhub_state_db)
        self.lock_manager = lock_manager or LockManager(settings.devhub_lock_dir)
        self.runner = runner or TerraformRunner(settings)

    def provision_environment(self, req: EnvironmentProvisionRequest) -> EnvironmentJobRecord:
        """Validates lock availability, records job state, and invokes Terraform provisioning."""
        namespace = req.target_namespace()
        resources = req.profile_summary()
        tf_vars = req.to_terraform_vars()

        with self.lock_manager.acquire("terraform-global"), self.lock_manager.acquire(namespace):
            job = self.job_store.create_job(
                action="provision",
                status="running",
                application=req.application,
                environment=req.environment,
                namespace=namespace,
                resource_profile=req.resource_profile,
                owner=req.owner,
                description=req.description,
                terraform_mode=self._settings.terraform_mode,
                resources=resources,
                message=f"Provisioning '{namespace}' via Terraform ({self._settings.terraform_mode})",
            )
            try:
                result = self.runner.execute("provision", tf_vars)
            except Exception as exc:
                self.job_store.update_job_status(job.job_id, status="failed", message=str(exc))
                raise

            final_status = "succeeded" if result.succeeded else "failed"
            updated = self.job_store.update_job_status(
                job.job_id,
                status=final_status,
                message=result.output,
            )
            self.job_store.upsert_environment(
                namespace=namespace,
                application=req.application,
                environment=req.environment,
                resource_profile=req.resource_profile,
                owner=req.owner,
                status="active" if result.succeeded else "failed",
                last_job_id=job.job_id,
            )
            return updated

    def destroy_environment(
        self,
        *,
        application: str,
        environment: str,
        actor_owner: str,
    ) -> EnvironmentJobRecord:
        """Verifies namespace safety and owner match before tearing down an environment."""
        namespace = compute_namespace(application, environment)
        existing = self.job_store.get_environment(namespace)
        if existing is None or existing.status != "active":
            raise EnvironmentNotFoundError(
                f"No active provisioned environment found for '{namespace}'"
            )

        verify_delete_authorized(
            application=application,
            environment=environment,
            expected_owner=existing.owner,
            actor_owner=actor_owner,
        )

        spec = RESOURCE_PROFILES[existing.resource_profile]
        resources = ResourceLimitsSummary(
            cpu_request=spec.cpu_request,
            memory_request=spec.memory_request,
            cpu_limit=spec.cpu_limit,
            memory_limit=spec.memory_limit,
            max_pods=spec.max_pods,
        )
        tf_vars: dict[str, str | int] = {
            "application": existing.application,
            "environment": existing.environment,
            "namespace": existing.namespace,
            "owner": existing.owner,
            "resource_profile": existing.resource_profile,
            "cpu_request": spec.cpu_request,
            "memory_request": spec.memory_request,
            "cpu_limit": spec.cpu_limit,
            "memory_limit": spec.memory_limit,
            "max_pods": spec.max_pods,
        }

        with self.lock_manager.acquire("terraform-global"), self.lock_manager.acquire(namespace):
            job = self.job_store.create_job(
                action="destroy",
                status="running",
                application=existing.application,
                environment=existing.environment,
                namespace=existing.namespace,
                resource_profile=existing.resource_profile,
                owner=existing.owner,
                description=f"Teardown of {existing.namespace} requested by {actor_owner}",
                terraform_mode=self._settings.terraform_mode,
                resources=resources,
                message=f"Destroying '{namespace}' via Terraform ({self._settings.terraform_mode})",
            )
            try:
                result = self.runner.execute("destroy", tf_vars)
            except Exception as exc:
                self.job_store.update_job_status(job.job_id, status="failed", message=str(exc))
                raise

            final_status = "deleted" if result.succeeded else "failed"
            updated = self.job_store.update_job_status(
                job.job_id,
                status=final_status,
                message=result.output,
            )
            self.job_store.upsert_environment(
                namespace=existing.namespace,
                application=existing.application,
                environment=existing.environment,
                resource_profile=existing.resource_profile,
                owner=existing.owner,
                status="deleted" if result.succeeded else "active",
                last_job_id=job.job_id,
            )
            return updated

    def get_job(self, job_id: str) -> EnvironmentJobRecord | None:
        return self.job_store.get_job(job_id)

    def list_jobs(
        self,
        *,
        application: str | None = None,
        environment: str | None = None,
        limit: int = 50,
    ) -> EnvironmentListResponse:
        items, total = self.job_store.list_jobs(
            application=application,
            environment=environment,
            limit=limit,
        )
        return EnvironmentListResponse(items=items, total=total)

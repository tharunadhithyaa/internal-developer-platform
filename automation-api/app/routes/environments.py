"""HTTP endpoints for provisioning, listing, inspecting, and deleting DevHub environments."""

from __future__ import annotations

from typing import Optional

from fastapi import APIRouter, Depends, Header, HTTPException, Query, Request, status

from app.schemas.environments import (
    EnvironmentJobRecord,
    EnvironmentListResponse,
    EnvironmentName,
    EnvironmentProvisionRequest,
)
from app.security.guardrails import validate_application_name, validate_owner_ref
from app.services.environment_service import EnvironmentNotFoundError, EnvironmentService
from app.services.lock_manager import EnvironmentLockedError

router = APIRouter(prefix="/api/v1/environments", tags=["environments"])


def _get_service(request: Request) -> EnvironmentService:
    return request.app.state.environment_service


def _require_actor_owner(
    x_devhub_owner: str | None = Header(default=None, alias="X-DevHub-Owner"),
) -> str:
    if not x_devhub_owner:
        raise HTTPException(
            status_code=status.HTTP_401_UNAUTHORIZED,
            detail="Missing required 'X-DevHub-Owner' header",
        )
    try:
        return validate_owner_ref(x_devhub_owner)
    except ValueError as exc:
        raise HTTPException(
            status_code=status.HTTP_422_UNPROCESSABLE_CONTENT,
            detail=str(exc),
        ) from exc


@router.post(
    "",
    response_model=EnvironmentJobRecord,
    status_code=status.HTTP_202_ACCEPTED,
)
def create_environment(
    payload: EnvironmentProvisionRequest,
    x_devhub_owner: str | None = Header(default=None, alias="X-DevHub-Owner"),
    service: EnvironmentService = Depends(_get_service),
) -> EnvironmentJobRecord:
    """Validates request guardrails, acquires serialized locks, and triggers Terraform provisioning."""
    if x_devhub_owner is not None:
        try:
            actor = validate_owner_ref(x_devhub_owner)
        except ValueError as exc:
            raise HTTPException(
                status_code=status.HTTP_422_UNPROCESSABLE_CONTENT,
                detail=str(exc),
            ) from exc
        if actor != payload.owner:
            raise HTTPException(
                status_code=status.HTTP_403_FORBIDDEN,
                detail="Header 'X-DevHub-Owner' must match request payload 'owner'",
            )

    try:
        return service.provision_environment(payload)
    except EnvironmentLockedError as exc:
        raise HTTPException(status_code=status.HTTP_409_CONFLICT, detail=str(exc)) from exc
    except ValueError as exc:
        raise HTTPException(status_code=status.HTTP_422_UNPROCESSABLE_CONTENT, detail=str(exc)) from exc
    except RuntimeError as exc:
        raise HTTPException(status_code=status.HTTP_503_SERVICE_UNAVAILABLE, detail=str(exc)) from exc


@router.get("", response_model=EnvironmentListResponse)
def list_environments(
    application: Optional[str] = Query(default=None),
    environment: Optional[EnvironmentName] = Query(default=None),
    limit: int = Query(default=50, ge=1, le=200),
    service: EnvironmentService = Depends(_get_service),
) -> EnvironmentListResponse:
    """Returns audit job records optionally filtered by application and environment."""
    safe_app: str | None = None
    if application is not None:
        try:
            safe_app = validate_application_name(application)
        except ValueError as exc:
            raise HTTPException(status_code=status.HTTP_422_UNPROCESSABLE_CONTENT, detail=str(exc)) from exc

    return service.list_jobs(application=safe_app, environment=environment, limit=limit)


@router.get("/{job_id}", response_model=EnvironmentJobRecord)
def get_environment_job(
    job_id: str,
    service: EnvironmentService = Depends(_get_service),
) -> EnvironmentJobRecord:
    """Fetches status and details for a single provisioning or teardown job."""
    job = service.get_job(job_id)
    if job is None:
        raise HTTPException(
            status_code=status.HTTP_404_NOT_FOUND,
            detail=f"Job '{job_id}' not found",
        )
    return job


@router.delete("/{application}/{environment}", response_model=EnvironmentJobRecord)
def delete_environment(
    application: str,
    environment: str,
    actor_owner: str = Depends(_require_actor_owner),
    service: EnvironmentService = Depends(_get_service),
) -> EnvironmentJobRecord:
    """Enforces reserved-name protection and exact owner verification before teardown."""
    try:
        return service.destroy_environment(
            application=application,
            environment=environment,
            actor_owner=actor_owner,
        )
    except ValueError as exc:
        raise HTTPException(status_code=status.HTTP_422_UNPROCESSABLE_CONTENT, detail=str(exc)) from exc
    except PermissionError as exc:
        raise HTTPException(status_code=status.HTTP_403_FORBIDDEN, detail=str(exc)) from exc
    except EnvironmentNotFoundError as exc:
        raise HTTPException(status_code=status.HTTP_404_NOT_FOUND, detail=str(exc)) from exc
    except EnvironmentLockedError as exc:
        raise HTTPException(status_code=status.HTTP_409_CONFLICT, detail=str(exc)) from exc
    except RuntimeError as exc:
        raise HTTPException(status_code=status.HTTP_503_SERVICE_UNAVAILABLE, detail=str(exc)) from exc

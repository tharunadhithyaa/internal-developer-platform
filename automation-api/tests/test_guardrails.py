"""Unit tests for Pydantic schemas, reserved-name blocks, and ownership guardrails."""

from __future__ import annotations

from pydantic import ValidationError
import pytest

from app.schemas.environments import EnvironmentProvisionRequest
from app.security.guardrails import (
    RESERVED_NAMES,
    compute_namespace,
    verify_delete_authorized,
)


def _valid_payload(**overrides: object) -> dict[str, object]:
    payload: dict[str, object] = {
        "application": "orders-api",
        "environment": "development",
        "resource_profile": "small",
        "owner": "group:default/backend-developers",
        "description": "Isolated development namespace for orders-api",
    }
    payload.update(overrides)
    return payload


def test_valid_request_maps_namespace_and_terraform_vars() -> None:
    req = EnvironmentProvisionRequest.model_validate(_valid_payload())
    assert req.target_namespace() == "orders-api-dev"

    tf_vars = req.to_terraform_vars()
    assert tf_vars == {
        "application": "orders-api",
        "environment": "development",
        "namespace": "orders-api-dev",
        "owner": "group:default/backend-developers",
        "resource_profile": "small",
        "cpu_request": "100m",
        "memory_request": "128Mi",
        "cpu_limit": "250m",
        "memory_limit": "256Mi",
        "max_pods": 4,
    }


@pytest.mark.parametrize("profile,expected_cpu", [("small", "100m"), ("medium", "250m"), ("large", "500m")])
def test_testing_environment_and_resource_profiles(profile: str, expected_cpu: str) -> None:
    req = EnvironmentProvisionRequest.model_validate(
        _valid_payload(environment="testing", resource_profile=profile, owner="user:default/tharunadhithyaa")
    )
    assert req.target_namespace() == "orders-api-testing"
    assert req.profile_summary().cpu_request == expected_cpu


@pytest.mark.parametrize("reserved", sorted(RESERVED_NAMES))
def test_all_reserved_names_are_rejected(reserved: str) -> None:
    with pytest.raises(ValidationError):
        EnvironmentProvisionRequest.model_validate(_valid_payload(application=reserved))


@pytest.mark.parametrize(
    "bad_name",
    [
        "ab",
        "a" * 31,
        "Orders-api",
        "orders_api",
        "-orders",
        "orders-",
        " orders-api ",
        "orders;rm -rf /",
        "orders$(id)",
        "../civicpulse",
    ],
)
def test_invalid_and_injection_application_names_rejected(bad_name: str) -> None:
    with pytest.raises(ValidationError):
        EnvironmentProvisionRequest.model_validate(_valid_payload(application=bad_name))


@pytest.mark.parametrize("bad_env", ["production", "prod", "staging", "default", "civicpulse"])
def test_disallowed_environments_rejected(bad_env: str) -> None:
    with pytest.raises(ValidationError):
        EnvironmentProvisionRequest.model_validate(_valid_payload(environment=bad_env))


@pytest.mark.parametrize("bad_profile", ["xlarge", "unlimited", "custom", ""])
def test_disallowed_resource_profiles_rejected(bad_profile: str) -> None:
    with pytest.raises(ValidationError):
        EnvironmentProvisionRequest.model_validate(_valid_payload(resource_profile=bad_profile))


def test_extra_fields_and_cli_flag_injection_rejected() -> None:
    with pytest.raises(ValidationError):
        EnvironmentProvisionRequest.model_validate(
            _valid_payload(terraform_flags="-var foo=bar", namespace="civicpulse")
        )


@pytest.mark.parametrize("bad_owner", ["admin", "group:default/bad team", "role:admin/root", ""])
def test_invalid_owner_ref_rejected(bad_owner: str) -> None:
    with pytest.raises(ValidationError):
        EnvironmentProvisionRequest.model_validate(_valid_payload(owner=bad_owner))


def test_whitespace_only_description_rejected() -> None:
    with pytest.raises(ValidationError):
        EnvironmentProvisionRequest.model_validate(_valid_payload(description="            "))


def test_delete_authorization_enforces_ownership_and_reserved_blocks() -> None:
    assert compute_namespace("catalog-worker", "testing") == "catalog-worker-testing"
    assert (
        verify_delete_authorized(
            application="catalog-worker",
            environment="development",
            expected_owner="group:default/backend-developers",
            actor_owner="group:default/backend-developers",
        )
        == "catalog-worker-dev"
    )

    with pytest.raises(PermissionError):
        verify_delete_authorized(
            application="catalog-worker",
            environment="development",
            expected_owner="group:default/backend-developers",
            actor_owner="user:default/other-user",
        )

    with pytest.raises(ValueError):
        verify_delete_authorized(
            application="civicpulse",
            environment="development",
            expected_owner="group:default/platform-team",
            actor_owner="group:default/platform-team",
        )

"""Input allowlists, reserved-namespace protection, and ownership checks."""

from __future__ import annotations

from dataclasses import dataclass
import re

APP_NAME_PATTERN = re.compile(r"^[a-z][a-z0-9-]{1,28}[a-z0-9]$")
OWNER_REF_PATTERN = re.compile(r"^(group|user):[a-z0-9-]+/[a-z0-9][a-z0-9._-]*$")

RESERVED_NAMES: frozenset[str] = frozenset(
    {
        "default",
        "kube-system",
        "kube-public",
        "kube-node-lease",
        "argocd",
        "monitoring",
        "civicpulse",
        "devhub",
        "traefik",
        "postgres",
    }
)

ENVIRONMENT_NAMESPACE_SUFFIX: dict[str, str] = {
    "development": "dev",
    "testing": "testing",
}


@dataclass(frozen=True)
class ResourceProfileSpec:
    """Bounded Kubernetes ResourceQuota & LimitRange values per profile tier."""

    cpu_request: str
    memory_request: str
    cpu_limit: str
    memory_limit: str
    max_pods: int


RESOURCE_PROFILES: dict[str, ResourceProfileSpec] = {
    "small": ResourceProfileSpec(
        cpu_request="100m",
        memory_request="128Mi",
        cpu_limit="250m",
        memory_limit="256Mi",
        max_pods=4,
    ),
    "medium": ResourceProfileSpec(
        cpu_request="250m",
        memory_request="256Mi",
        cpu_limit="500m",
        memory_limit="512Mi",
        max_pods=6,
    ),
    "large": ResourceProfileSpec(
        cpu_request="500m",
        memory_request="512Mi",
        cpu_limit="1000m",
        memory_limit="1Gi",
        max_pods=10,
    ),
}


def validate_application_name(name: str) -> str:
    """Validates lowercase DNS-safe application name and blocks reserved namespaces."""
    if not isinstance(name, str) or not APP_NAME_PATTERN.fullmatch(name):
        raise ValueError(
            "application must be 3-30 lowercase alphanumeric/hyphen characters starting and ending alphanumeric"
        )
    if name in RESERVED_NAMES:
        raise ValueError(f"application name '{name}' is reserved and cannot be managed by DevHub")
    return name


def validate_owner_ref(owner: str) -> str:
    """Validates Backstage Group/User entity reference format."""
    if not isinstance(owner, str) or not OWNER_REF_PATTERN.fullmatch(owner):
        raise ValueError("owner must match 'group:<namespace>/<name>' or 'user:<namespace>/<name>'")
    return owner


def compute_namespace(application: str, environment: str) -> str:
    """Deterministically maps validated (application, environment) to an isolated namespace."""
    safe_app = validate_application_name(application)
    suffix = ENVIRONMENT_NAMESPACE_SUFFIX.get(environment)
    if suffix is None:
        raise ValueError(f"environment '{environment}' is not allowed (permitted: development, testing)")
    namespace = f"{safe_app}-{suffix}"
    if namespace in RESERVED_NAMES:
        raise ValueError(f"computed namespace '{namespace}' is protected")
    return namespace


def verify_delete_authorized(
    application: str,
    environment: str,
    expected_owner: str,
    actor_owner: str,
) -> str:
    """Enforces reserved-name protection and exact owner match before deletion."""
    namespace = compute_namespace(application, environment)
    safe_expected = validate_owner_ref(expected_owner)
    safe_actor = validate_owner_ref(actor_owner)
    if safe_actor != safe_expected:
        raise PermissionError(
            f"owner '{safe_actor}' is not authorized to delete environment '{namespace}' owned by '{safe_expected}'"
        )
    return namespace

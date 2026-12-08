"""SQLite-backed job audit history and active environment ownership store."""

from __future__ import annotations

from dataclasses import dataclass
from datetime import datetime, timezone
import json
from pathlib import Path
import sqlite3
import threading
from typing import Optional
import uuid

from app.schemas.environments import (
    EnvironmentJobRecord,
    EnvironmentName,
    JobAction,
    JobStatus,
    ResourceLimitsSummary,
    ResourceProfileName,
)


def _utc_now_iso() -> str:
    return datetime.now(timezone.utc).isoformat()


@dataclass(frozen=True)
class StoredEnvironment:
    """Current materialized state and owner for a managed K3s namespace."""

    namespace: str
    application: str
    environment: EnvironmentName
    resource_profile: ResourceProfileName
    owner: str
    status: str
    last_job_id: str
    updated_at: str


class JobStore:
    """Thread-safe SQLite store for provisioning jobs and environment ownership."""

    def __init__(self, db_path: str | Path) -> None:
        self._db_path = Path(db_path)
        self._db_path.parent.mkdir(parents=True, exist_ok=True)
        self._lock = threading.Lock()
        self._init_schema()

    def _connect(self) -> sqlite3.Connection:
        conn = sqlite3.connect(str(self._db_path), timeout=10.0)
        conn.row_factory = sqlite3.Row
        return conn

    def _init_schema(self) -> None:
        with self._lock, self._connect() as conn:
            conn.executescript(
                """
                CREATE TABLE IF NOT EXISTS jobs (
                    job_id TEXT PRIMARY KEY,
                    action TEXT NOT NULL,
                    status TEXT NOT NULL,
                    application TEXT NOT NULL,
                    environment TEXT NOT NULL,
                    namespace TEXT NOT NULL,
                    resource_profile TEXT NOT NULL,
                    owner TEXT NOT NULL,
                    description TEXT NOT NULL,
                    terraform_mode TEXT NOT NULL,
                    resources_json TEXT NOT NULL,
                    message TEXT NOT NULL,
                    created_at TEXT NOT NULL,
                    updated_at TEXT NOT NULL
                );

                CREATE TABLE IF NOT EXISTS environments (
                    namespace TEXT PRIMARY KEY,
                    application TEXT NOT NULL,
                    environment TEXT NOT NULL,
                    resource_profile TEXT NOT NULL,
                    owner TEXT NOT NULL,
                    status TEXT NOT NULL,
                    last_job_id TEXT NOT NULL,
                    updated_at TEXT NOT NULL
                );
                """
            )

    @staticmethod
    def _row_to_job(row: sqlite3.Row) -> EnvironmentJobRecord:
        resources = ResourceLimitsSummary.model_validate(json.loads(row["resources_json"]))
        return EnvironmentJobRecord(
            job_id=row["job_id"],
            action=row["action"],
            status=row["status"],
            application=row["application"],
            environment=row["environment"],
            namespace=row["namespace"],
            resource_profile=row["resource_profile"],
            owner=row["owner"],
            terraform_mode=row["terraform_mode"],
            resources=resources,
            created_at=row["created_at"],
            updated_at=row["updated_at"],
            message=row["message"],
        )

    def create_job(
        self,
        *,
        action: JobAction,
        status: JobStatus,
        application: str,
        environment: EnvironmentName,
        namespace: str,
        resource_profile: ResourceProfileName,
        owner: str,
        description: str,
        terraform_mode: str,
        resources: ResourceLimitsSummary,
        message: str,
    ) -> EnvironmentJobRecord:
        job_id = str(uuid.uuid4())
        now = _utc_now_iso()
        resources_json = resources.model_dump_json()

        with self._lock, self._connect() as conn:
            conn.execute(
                """
                INSERT INTO jobs (
                    job_id, action, status, application, environment, namespace,
                    resource_profile, owner, description, terraform_mode,
                    resources_json, message, created_at, updated_at
                ) VALUES (?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?)
                """,
                (
                    job_id,
                    action,
                    status,
                    application,
                    environment,
                    namespace,
                    resource_profile,
                    owner,
                    description,
                    terraform_mode,
                    resources_json,
                    message,
                    now,
                    now,
                ),
            )
            row = conn.execute("SELECT * FROM jobs WHERE job_id = ?", (job_id,)).fetchone()
        assert row is not None
        return self._row_to_job(row)

    def update_job_status(self, job_id: str, *, status: JobStatus, message: str) -> EnvironmentJobRecord:
        now = _utc_now_iso()
        with self._lock, self._connect() as conn:
            conn.execute(
                "UPDATE jobs SET status = ?, message = ?, updated_at = ? WHERE job_id = ?",
                (status, message, now, job_id),
            )
            row = conn.execute("SELECT * FROM jobs WHERE job_id = ?", (job_id,)).fetchone()
        if row is None:
            raise KeyError(f"Unknown job_id '{job_id}'")
        return self._row_to_job(row)

    def get_job(self, job_id: str) -> Optional[EnvironmentJobRecord]:
        with self._lock, self._connect() as conn:
            row = conn.execute("SELECT * FROM jobs WHERE job_id = ?", (job_id,)).fetchone()
        return self._row_to_job(row) if row is not None else None

    def list_jobs(
        self,
        *,
        application: str | None = None,
        environment: str | None = None,
        limit: int = 50,
    ) -> tuple[list[EnvironmentJobRecord], int]:
        clauses: list[str] = []
        params: list[object] = []
        if application is not None:
            clauses.append("application = ?")
            params.append(application)
        if environment is not None:
            clauses.append("environment = ?")
            params.append(environment)

        where = f"WHERE {' AND '.join(clauses)}" if clauses else ""
        with self._lock, self._connect() as conn:
            total = conn.execute(f"SELECT COUNT(*) FROM jobs {where}", params).fetchone()[0]
            rows = conn.execute(
                f"SELECT * FROM jobs {where} ORDER BY created_at DESC LIMIT ?",
                [*params, limit],
            ).fetchall()
        return [self._row_to_job(row) for row in rows], int(total)

    def upsert_environment(
        self,
        *,
        namespace: str,
        application: str,
        environment: EnvironmentName,
        resource_profile: ResourceProfileName,
        owner: str,
        status: str,
        last_job_id: str,
    ) -> StoredEnvironment:
        now = _utc_now_iso()
        with self._lock, self._connect() as conn:
            conn.execute(
                """
                INSERT INTO environments (
                    namespace, application, environment, resource_profile,
                    owner, status, last_job_id, updated_at
                ) VALUES (?, ?, ?, ?, ?, ?, ?, ?)
                ON CONFLICT(namespace) DO UPDATE SET
                    resource_profile = excluded.resource_profile,
                    owner = excluded.owner,
                    status = excluded.status,
                    last_job_id = excluded.last_job_id,
                    updated_at = excluded.updated_at
                """,
                (
                    namespace,
                    application,
                    environment,
                    resource_profile,
                    owner,
                    status,
                    last_job_id,
                    now,
                ),
            )
        env = self.get_environment(namespace)
        assert env is not None
        return env

    def get_environment(self, namespace: str) -> Optional[StoredEnvironment]:
        with self._lock, self._connect() as conn:
            row = conn.execute(
                "SELECT * FROM environments WHERE namespace = ?", (namespace,)
            ).fetchone()
        if row is None:
            return None
        return StoredEnvironment(
            namespace=row["namespace"],
            application=row["application"],
            environment=row["environment"],
            resource_profile=row["resource_profile"],
            owner=row["owner"],
            status=row["status"],
            last_job_id=row["last_job_id"],
            updated_at=row["updated_at"],
        )

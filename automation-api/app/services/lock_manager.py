"""Serialized locking for environment provisioning and teardown operations."""

from __future__ import annotations

from contextlib import contextmanager
from pathlib import Path
import threading
from typing import Iterator

try:
    import fcntl
except ImportError:  # pragma: no cover - Windows fallback uses in-process locks only
    fcntl = None  # type: ignore[assignment]


class EnvironmentLockedError(RuntimeError):
    """Raised when an operation is already running for the target environment."""


class LockManager:
    """Prevents concurrent Terraform runs against the same target key or global state."""

    def __init__(self, lock_dir: str | Path) -> None:
        self._lock_dir = Path(lock_dir)
        self._lock_dir.mkdir(parents=True, exist_ok=True)
        self._guard = threading.Lock()
        self._active_keys: set[str] = set()

    @contextmanager
    def acquire(self, key: str) -> Iterator[None]:
        """Acquires a non-blocking exclusive lock for `key`, raising EnvironmentLockedError if busy."""
        safe_key = key.replace("/", "_")
        lock_file = self._lock_dir / f"{safe_key}.lock"

        with self._guard:
            if safe_key in self._active_keys:
                raise EnvironmentLockedError(
                    f"Operation already in progress for '{safe_key}'"
                )
            self._active_keys.add(safe_key)

        fh = None
        locked = False
        try:
            fh = lock_file.open("a+", encoding="utf-8")
            if fcntl is not None:
                try:
                    fcntl.flock(fh.fileno(), fcntl.LOCK_EX | fcntl.LOCK_NB)
                    locked = True
                except BlockingIOError as exc:
                    raise EnvironmentLockedError(
                        f"OS lock active for '{safe_key}'"
                    ) from exc
            yield
        finally:
            if fh is not None:
                try:
                    if locked and fcntl is not None:
                        fcntl.flock(fh.fileno(), fcntl.LOCK_UN)
                finally:
                    fh.close()
            with self._guard:
                self._active_keys.discard(safe_key)

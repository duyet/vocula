"""Where Timbre keeps data on this Mac, and the token that guards the local service."""

import os
import secrets
from pathlib import Path

HOST = "127.0.0.1"
PORT = int(os.environ.get("TIMBRE_PORT", "47821"))


def data_dir() -> Path:
    default = Path.home() / "Library" / "Application Support" / "Timbre"
    path = Path(os.environ.get("TIMBRE_HOME", default))
    path.mkdir(parents=True, exist_ok=True)
    return path


def token() -> str:
    """Read the service token, creating it (owner-readable only) on first use."""
    path = data_dir() / "token"
    try:
        fd = os.open(path, os.O_WRONLY | os.O_CREAT | os.O_EXCL, 0o600)
    except FileExistsError:
        return path.read_text().strip()
    value = secrets.token_urlsafe(32)
    with os.fdopen(fd, "w") as handle:
        handle.write(value)
    return value

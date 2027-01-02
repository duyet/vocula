"""Talk to the Vocula service, starting it if it is not running."""

import json
import subprocess
import sys
import time
import urllib.error
import urllib.request

from .paths import HOST, PORT, data_dir, token

GENERATION_TIMEOUT = 30 * 60
# Ignore http_proxy settings: this traffic must never leave the Mac.
_opener = urllib.request.build_opener(urllib.request.ProxyHandler({}))


class ServiceError(Exception):
    pass


def _send(method: str, path: str, payload: dict | None, timeout: float):
    request = urllib.request.Request(
        f"http://{HOST}:{PORT}{path}",
        data=json.dumps(payload).encode() if payload is not None else None,
        method=method,
        headers={"Authorization": f"Bearer {token()}", "Content-Type": "application/json"},
    )
    try:
        with _opener.open(request, timeout=timeout) as response:
            return json.load(response)
    except urllib.error.HTTPError as error:
        raise ServiceError(json.load(error).get("error", str(error))) from error


def ensure_running() -> None:
    try:
        _send("GET", "/health", None, 2)
        return
    except urllib.error.URLError:
        pass
    log = data_dir() / "service.log"
    with open(log, "ab") as handle:
        subprocess.Popen(
            # Claude Code starts us inside the open project. Without -P its files could pose as our modules.
            [sys.executable, "-P", "-m", "vocula.service"],
            stdin=subprocess.DEVNULL,
            stdout=handle,
            stderr=handle,
            start_new_session=True,
        )
    for _ in range(100):
        time.sleep(0.2)
        try:
            _send("GET", "/health", None, 2)
            return
        except urllib.error.URLError:
            continue
    raise ServiceError(f"The Vocula service did not start. See {log}.")


def call(method: str, path: str, payload: dict | None = None):
    ensure_running()
    return _send(method, path, payload, GENERATION_TIMEOUT)

"""Which models there are, as registry/v1.json in Vocula's repository describes them.

It only describes. Code that runs a model, whose files may be fetched and which model is the default are
in this program, so a wrong entry can offer a bad model but never run code or change a setting.
"""

import http.client
import json
import re
import threading
import time
import urllib.error
import urllib.request
from pathlib import Path

from jsonschema import Draft202012Validator
from jsonschema.exceptions import ValidationError
from jsonschema.validators import extend

from . import __version__
from .downloads import OWNERS, WHO, File, Part, opener
from .models import ADAPTERS, DEFAULT_MODEL, STT_MODEL, Spec
from .paths import data_dir

ADDRESS = "https://raw.githubusercontent.com/duyet/vocula/main/registry/v1.json"
CHECK_SECONDS = 24 * 3600
RETRY_SECONDS = 3600
TIMEOUT_SECONDS = 10
MAX_BYTES = 1_000_000
# A copy of the repository's file, so that a new app works before it asked anybody.
SHIPPED = Path(__file__).with_name("registry.json")
SCHEMA = Path(__file__).with_name("registry.schema.json")

_opener = opener("scheme", "netloc")


def _whole(validator, pattern, text, schema):
    """A pattern has to match all of the text: `$` alone lets a line break at the end through."""
    if isinstance(text, str) and not re.fullmatch(pattern, text, re.ASCII):
        yield ValidationError(f"{text[:80]!r} does not match {pattern!r}")


# A choice this version does not know leaves a model out. It must not make the whole file invalid.
_validator = extend(Draft202012Validator, {"pattern": _whole, "enum": lambda *_: None})(
    json.loads(SCHEMA.read_text())
)


def read(content: str) -> dict:
    """The registry in `content`, or a ValueError if any of it is wrong."""
    try:
        data = json.loads(content)
        _validator.validate(data)
    except (ValidationError, RecursionError) as error:
        raise ValueError(str(getattr(error, "message", error))[:300]) from error
    builds = [build for model in data["models"] for build in model["builds"]]
    if len({build["id"] for build in builds}) < len(builds):
        raise ValueError("Two builds have the same id.")
    known: dict[str, dict] = {}
    for part in (part for build in builds for part in build["parts"]):
        # A Mac's disk does not tell A from a.
        if len({file["path"].lower() for file in part["files"]}) < len(part["files"]):
            raise ValueError(f"A file of {part['repo']} is listed twice.")
        # A repository has one folder on a Mac, so a second build would get the files of the first.
        if known.setdefault(part["repo"].lower(), part) != part:
            raise ValueError(f"{part['repo']} is listed at two commits, or with other files.")
    return data


def numbers(version: str) -> list[int]:
    return [int(number) for number in version.split(".")]


def specs(data: dict) -> dict[str, Spec]:
    """The builds this version can run. What needs a newer Vocula is left out."""
    found = {}
    for model in data["models"]:
        for build in model["builds"]:
            adapter = ADAPTERS.get(build["adapter"])
            if (
                not adapter
                or adapter.kind != model["kind"]
                or build["runtime"] != "mlx"
                or "mac" not in build["devices"]
                or numbers(build["needs_vocula"]) > numbers(__version__)
                or any(part["repo"].split("/")[0] not in OWNERS for part in build["parts"])
            ):
                continue
            found[build["id"]] = Spec(
                id=build["id"],
                label=model["name"] if len(model["builds"]) == 1 else f"{model['name']} {build['label']}",
                codes=tuple(model["languages"]),
                parts=tuple(
                    Part(
                        part["repo"],
                        part["revision"],
                        tuple(File(file["path"], file["bytes"], file["sha256"]) for file in part["files"]),
                    )
                    for part in build["parts"]
                ),
                adapter=adapter,
                tested=bool(build["measured"]),
                memory_gb=(build["memory_gb"] or {}).get("mac"),
                offered=model["status"] == "offered",
            )
    for needed, kind in ((DEFAULT_MODEL, "voice"), (STT_MODEL, "listening")):
        if needed not in found or found[needed].adapter.kind != kind or not found[needed].offered:
            raise ValueError(f"It offers no {needed} that this version can run.")
    return found


def _ask(etag: str) -> tuple[str, str] | None:
    """The file and its ETag, or None if it is still the one with `etag`."""
    request = urllib.request.Request(ADDRESS, headers=WHO | ({"If-None-Match": etag} if etag else {}))
    until = time.monotonic() + TIMEOUT_SECONDS
    try:
        with _opener.open(request, timeout=TIMEOUT_SECONDS) as answer:
            content = b""
            while data := answer.read1(MAX_BYTES):
                content += data
                if len(content) > MAX_BYTES:
                    raise ValueError("It is too large.")
                if time.monotonic() > until:
                    raise TimeoutError("It took too long.")
            return content.decode(), answer.headers.get("ETag", "")
    except urllib.error.HTTPError as error:
        if error.code == 304:
            return None
        raise


class Registry:
    """The newest valid copy: the one that came with the app, or one fetched since."""

    def __init__(self):
        self.data: dict = {}
        self._lock = threading.Lock()
        self.serial = 0
        self.specs: dict[str, Spec] = {}
        self._content, self._etag, self._checked = "", "", 0.0
        self._use(SHIPPED.read_text())
        try:
            saved = json.loads(self._file.read_text())
            self._use(saved["content"])
            self._etag, self._checked = saved["etag"], saved["checked"]
        except FileNotFoundError:
            pass
        except (OSError, ValueError, KeyError, TypeError) as error:
            print(f"The saved model registry is not used: {error}")

    @property
    def _file(self) -> Path:
        return data_dir() / "registry.json"

    def _use(self, content: str) -> None:
        data = read(content)
        # Or an old file could bring back a model that was withdrawn.
        if data["serial"] < self.serial:
            raise ValueError("It is older than the one in use.")
        self.specs = specs(data)
        self.data = data
        self.serial, self._content = data["serial"], content

    def refresh(self, after: float = CHECK_SECONDS) -> None:
        """Ask for a newer copy `after` this many seconds. Whatever goes wrong, the one in use stays."""
        with self._lock:
            if not 0 <= time.time() - self._checked < after:
                self._refresh()

    def _refresh(self) -> None:
        try:
            try:
                if answer := _ask(self._etag):
                    self._use(answer[0])
                    self._etag = answer[1]
            except OSError:
                raise  # Ask again in an hour. Some of them are a ValueError too.
            except ValueError as error:
                print(f"The fetched model registry is not used: {error}")
            self._checked = time.time()
            draft = self._file.with_suffix(".incomplete")
            draft.write_text(json.dumps({"etag": self._etag, "checked": self._checked, "content": self._content}))
            draft.replace(self._file)
        except (OSError, http.client.HTTPException) as error:
            print(f"Could not ask for the model registry: {error}")

    def keep_fresh(self) -> None:
        while True:
            self.refresh()
            time.sleep(RETRY_SECONDS)

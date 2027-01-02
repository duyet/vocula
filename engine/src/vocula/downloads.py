"""Model files on this Mac. Only files the registry lists are fetched, and only the right size and SHA-256 counts.

They lie as the Hugging Face library lays out its own cache, so a model library that asks for a repository
by name gets the copy checked here. See `keep_libraries_offline`.
"""

import hashlib
import http.client
import json
import os
import shutil
import ssl
import time
import urllib.error
import urllib.request
from collections.abc import Callable, Iterator
from dataclasses import astuple, dataclass
from pathlib import Path
from urllib.parse import urlsplit

import truststore

from .paths import data_dir
from .voices import VoiceError

ADDRESS = "https://huggingface.co"
# Whose files may be fetched, whatever the registry says.
OWNERS = frozenset({"mlx-community"})
# All a server learns about who asks, besides the address of this network.
WHO = {"User-Agent": "Vocula"}
CHUNK = 1024 * 1024
TIMEOUT_SECONDS = 30
TRIES = 5
STALE_SECONDS = 600

# Where other programs, and Vocula until 0.1.5, keep models. Read before `keep_libraries_offline` changes it.
SHARED = Path(
    os.environ.get("HF_HUB_CACHE") or Path(os.environ.get("HF_HOME") or "~/.cache/huggingface", "hub")
).expanduser()


@dataclass(frozen=True)
class File:
    path: str
    size: int
    sha256: str


@dataclass(frozen=True)
class Part:
    """Files of one repository at one commit."""

    repo: str
    revision: str
    files: tuple[File, ...]

    @property
    def name(self) -> str:
        return f"models--{self.repo.replace('/', '--')}"

    @property
    def size(self) -> int:
        return sum(file.size for file in self.files)


def root() -> Path:
    return data_dir() / "models"


def keep_libraries_offline() -> None:
    """Model libraries find what was checked here, and ask nobody else: no newer files, no code, no usage reports.

    Call it before anything imports `huggingface_hub`, which reads these once.
    """
    os.environ |= {"HF_HUB_CACHE": str(root()), "HF_HUB_OFFLINE": "1"}


class _Redirects(urllib.request.HTTPRedirectHandler):
    """Follows an answer to another address only if `same`, parts of the address, stay as they are."""

    def __init__(self, same: tuple[str, ...]):
        self.same = same

    def redirect_request(self, req, fp, code, msg, headers, newurl):
        before, after = urlsplit(req.full_url), urlsplit(newurl)
        if any(getattr(before, part) != getattr(after, part) for part in self.same):
            return None  # The answer then counts as an error.
        return super().redirect_request(req, fp, code, msg, headers, newurl)


def opener(*same: str) -> urllib.request.OpenerDirector:
    """Trusts what macOS trusts, and follows a redirect only if these parts of the address stay."""
    secure = truststore.SSLContext(ssl.PROTOCOL_TLS_CLIENT)
    return urllib.request.build_opener(urllib.request.HTTPSHandler(context=secure), _Redirects(same))


# Hugging Face hands large files to other hosts, but never to an open connection.
_opener = opener("scheme")


def _is_here(path: Path, file: File) -> bool:
    return path.is_file() and path.stat().st_size == file.size


def folder(part: Part) -> Path | None:
    """Where the files are, or None before all of them are here.

    An older revision stays in use: a voice may sound different with a newer one, so only the person changes it.
    """
    home = root() / part.name
    try:
        revision = (home / "refs" / "main").read_text()
    except FileNotFoundError:
        return None
    here = home / "snapshots" / revision
    files = part.files if revision == part.revision else _files(home, revision)
    return here if files and all(_is_here(here / file.path, file) for file in files) else None


def _files(home: Path, revision: str) -> tuple[File, ...]:
    """What a revision that was fetched once consists of. The registry may list a newer one by now."""
    try:
        return tuple(File(*file) for file in json.loads((home / "lists" / f"{revision}.json").read_text()))
    except FileNotFoundError:
        return ()


def _write(path: Path, text: str) -> None:
    """The whole text, or what was there before."""
    path.parent.mkdir(exist_ok=True)
    draft = path.with_suffix(".new")
    draft.write_text(text)
    draft.replace(path)


def fetch(parts: tuple[Part, ...], progress: Callable[[str, int], None] = lambda stage, done: None) -> None:
    """Get what is missing. `progress` hears "checking" or "downloading", and the bytes that are here by then."""
    done = 0
    for part in parts:
        if part.repo.split("/")[0] not in OWNERS:
            raise ValueError(f"Nothing may be fetched from {part.repo}.")
        drop_stale_partials(part.repo)
        home = root() / part.name
        for file in part.files:
            target = home / "snapshots" / part.revision / file.path
            # The registry's schema allows no such path. This also stops at a link that leads out.
            if not target.resolve().is_relative_to(root().resolve()):
                raise ValueError(f"{file.path} is outside the model folder.")
            if not _is_here(target, file):
                target.parent.mkdir(parents=True, exist_ok=True)
                draft = target.with_name(f"{target.name}.incomplete")
                try:
                    if not _reuse(part, file, draft, lambda: progress("checking", done)):
                        _download(part, file, draft, lambda more: progress("downloading", done + more))
                    draft.replace(target)
                finally:
                    draft.unlink(missing_ok=True)
            done += file.size
            progress("downloading", done)
    # Last: this is what makes the files count. All parts change together, as a model cannot run on old and new ones.
    for part in parts:
        _write(root() / part.name / "lists" / f"{part.revision}.json", json.dumps([astuple(file) for file in part.files]))
    for part in parts:
        _write(root() / part.name / "refs" / "main", part.revision)


def _reuse(part: Part, file: File, draft: Path, checking: Callable[[], None]) -> bool:
    """Take the same file from another program's downloads, or an older Vocula's. A link needs no space."""
    for known in SHARED.glob(f"{part.name}/snapshots/*/{file.path}"):
        if not _is_here(known, file):
            continue
        checking()
        draft.unlink(missing_ok=True)
        try:
            os.link(known.resolve(), draft)
        except OSError:  # On another disk.
            shutil.copyfile(known, draft)
        with open(draft, "rb") as content:
            if hashlib.file_digest(content, "sha256").hexdigest() == file.sha256:
                return True
    return False


def _download(part: Part, file: File, draft: Path, progress: Callable[[int], None]) -> None:
    digest, done = hashlib.sha256(), 0
    draft.unlink(missing_ok=True)  # It may be a link to a file of another program.
    with open(draft, "xb") as out:
        for data in _stream(f"{ADDRESS}/{part.repo}/resolve/{part.revision}/{file.path}", file.size):
            done += len(data)
            if done > file.size:
                break
            out.write(data)
            digest.update(data)
            progress(done)
        out.flush()
        os.fsync(out.fileno())  # Or a power cut could leave a file of the right size without its content.
    if done != file.size or digest.hexdigest() != file.sha256:
        raise VoiceError("A file is not what Vocula expected, so it was removed. Try again.")


def _stream(url: str, size: int) -> Iterator[bytes]:
    """The bytes at `url`, going on where the connection broke."""
    done, failures = 0, 0
    while done < size:
        try:
            request = urllib.request.Request(url, headers=WHO | ({"Range": f"bytes={done}-"} if done else {}))
            with _opener.open(request, timeout=TIMEOUT_SECONDS) as answer:
                if done and answer.status != 206:
                    raise ConnectionError("The server cannot go on with a download.")
                while data := answer.read(CHUNK):
                    done += len(data)
                    failures = 0
                    yield data
            if done < size:
                raise ConnectionError("The connection was lost.")
        except (OSError, http.client.HTTPException) as error:
            failures += 1
            refused = isinstance(error, urllib.error.HTTPError) and error.code < 500
            if refused or failures == TRIES:
                raise
            time.sleep(failures)


def drop_partials() -> None:
    """Delete what a service that was stopped left half done. Only at its start, when nothing is being fetched."""
    for partial in root().rglob("*.incomplete"):
        partial.unlink()


def drop_stale_partials(repo: str) -> None:
    """Delete half-downloaded files that nothing is writing, left in the shared folder by an older Vocula."""
    for partial in Path(SHARED, f"models--{repo.replace('/', '--')}", "blobs").glob("*.incomplete"):
        try:
            if time.time() - partial.stat().st_mtime > STALE_SECONDS:
                partial.unlink()
        except OSError:
            pass  # Someone else finished or removed it.

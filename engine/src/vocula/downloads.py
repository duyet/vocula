"""Model files on this Mac. Only files the registry lists are fetched, and only the right size and SHA-256 counts.

They lie as the Hugging Face library lays out its own cache, so a model library that asks for a repository
by name gets the copy checked here. See `keep_libraries_offline`.
"""

import contextlib
import errno
import hashlib
import http.client
import json
import os
import shutil
import ssl
import stat
import time
import urllib.error
import urllib.request
from collections import Counter
from collections.abc import Callable, Iterable, Iterator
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
    if not (revision := _revision(home)):
        return None
    here = home / "snapshots" / revision
    files = part.files if revision == part.revision else _files(home, revision)
    return here if files and all(_is_here(here / file.path, file) for file in files) else None


def _revision(home: Path) -> str | None:
    """The revision in use."""
    try:
        return (home / "refs" / "main").read_text()
    except FileNotFoundError:
        return None


def _files(home: Path, revision: str) -> tuple[File, ...]:
    """What a revision that was fetched once consists of. The registry may list a newer one by now."""
    try:
        return tuple(File(*file) for file in json.loads((home / "lists" / f"{revision}.json").read_text()))
    except FileNotFoundError:
        return ()


def _write(path: Path, text: str) -> None:
    """The whole text, or what was there before."""
    path.parent.mkdir(parents=True, exist_ok=True)
    draft = path.with_suffix(".new")
    draft.write_text(text)
    draft.replace(path)


def fetch(
    parts: tuple[Part, ...], progress: Callable[[str, int], None] = lambda stage, done: None, network: bool = True
) -> None:
    """Get what is missing. `progress` hears "checking" or "downloading", and the bytes that are here by then.

    It hears them often, and may raise an exception to stop: what is here stays.
    """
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
                checking = lambda: progress("checking", done)
                try:
                    if not _reuse(part, file, target, checking):
                        if not network:
                            raise VoiceError(f"{file.path} is damaged.")
                        _download(part, file, target, checking, lambda more: progress("downloading", done + more))
                except OSError as error:
                    if error.errno not in (errno.ENOSPC, errno.EDQUOT):
                        raise
                    raise VoiceError(
                        "This Mac has no space left. Free some and try again: the download goes on where it stopped."
                    ) from error
            done += file.size
            progress("downloading", done)
    # Last: this is what makes the files count. All parts change together, as a model cannot run on old and new ones.
    for part in parts:
        files = json.dumps([astuple(file) for file in part.files])
        _write(root() / part.name / "lists" / f"{part.revision}.json", files)
    for part in parts:
        _write(root() / part.name / "refs" / "main", part.revision)


def adopt(models: Iterable[tuple[Part, ...]]) -> None:
    """Take over models that lie complete in the shared cache, where Vocula until 0.1.5 kept its own. No network.

    Once: a model that the person removes here must not come back.
    """
    done = root() / "adopted"
    if done.exists():
        return
    for parts in models:
        if all(any(_shared(part, file)) for part in parts for file in part.files):
            try:
                fetch(parts, network=False)
            except (OSError, VoiceError) as error:
                print(f"{parts[0].repo} is not used from the shared cache: {error}")
    _write(done, "")


def _shared(part: Part, file: File) -> Iterator[Path]:
    """What may be the same file among another program's downloads. Only its hash can tell."""
    return (path for path in SHARED.glob(f"{part.name}/snapshots/*/{file.path}") if _is_here(path, file))


def _kept(part: Part, file: File) -> Iterator[Path]:
    """The same file in another version that Vocula has."""
    home = root() / part.name
    for known in home.glob("lists/*.json"):
        path = home / "snapshots" / known.stem / file.path
        if file in _files(home, known.stem) and _is_here(path, file):
            yield path


def _hash(path: Path, checking: Callable[[], None]) -> "hashlib._Hash":
    digest = hashlib.sha256()
    with open(path, "rb") as content:
        while data := content.read(CHUNK):
            checking()
            digest.update(data)
    return digest


def _reuse(part: Part, file: File, target: Path, checking: Callable[[], None]) -> bool:
    """Take the same file from the version in use, or from another program's downloads."""
    draft = target.with_name(f"{target.name}.reused")
    for known in (*_kept(part, file), *_shared(part, file)):
        try:
            draft.unlink(missing_ok=True)
            # A link needs no space. Small files are copied: an edit over there would change a link too.
            if file.path.endswith(".safetensors"):
                with contextlib.suppress(OSError):  # On another disk.
                    os.link(known.resolve(), draft)
            if not draft.exists():
                shutil.copyfile(known, draft)
            if _hash(draft, checking).hexdigest() == file.sha256:
                draft.replace(target)
                return True
        finally:
            draft.unlink(missing_ok=True)
    return False


def _download(
    part: Part, file: File, target: Path, checking: Callable[[], None], progress: Callable[[int], None]
) -> None:
    """Fetch a file, or the rest of one. What has arrived stays when the connection or this service ends."""
    draft = target.with_name(f"{target.name}.incomplete")
    digest, done = _begun(draft, file, checking)
    with open(draft, "ab") as out:
        for start, data in _stream(f"{ADDRESS}/{part.repo}/resolve/{part.revision}/{file.path}", done, file.size):
            if start < done:  # The server cannot go on, and sends all of it again.
                out.truncate(0)
                digest, done = hashlib.sha256(), 0
            out.write(data)
            digest.update(data)
            done += len(data)
            progress(done)
        out.flush()
        os.fsync(out.fileno())  # Or a power cut could leave a file of the right size without its content.
    if done != file.size or digest.hexdigest() != file.sha256:
        draft.unlink()
        raise VoiceError("A file is not what Vocula expected, so it was removed. Try again.")
    draft.replace(target)


def _begun(draft: Path, file: File, checking: Callable[[], None]) -> tuple["hashlib._Hash", int]:
    """The hash and the size of what an earlier try left."""
    try:
        left = draft.lstat()
    except FileNotFoundError:
        return hashlib.sha256(), 0
    # Never write into a link: the other end may belong to another program.
    if not stat.S_ISREG(left.st_mode) or left.st_nlink > 1 or left.st_size > file.size:
        draft.unlink()
        return hashlib.sha256(), 0
    return _hash(draft, checking), left.st_size


def _stream(url: str, done: int, size: int) -> Iterator[tuple[int, bytes]]:
    """The bytes at `url` from `done` on, each with its place, going on where the connection broke.

    None at all after each failure, so that a person who stops it then is heard.
    """
    failures = 0
    while done < size:
        try:
            request = urllib.request.Request(url, headers=WHO | ({"Range": f"bytes={done}-"} if done else {}))
            with _opener.open(request, timeout=TIMEOUT_SECONDS) as answer:
                if answer.status != 206:
                    done = 0
                while done <= size and (data := answer.read1(CHUNK)):
                    yield done, data
                    done += len(data)
                    failures = 0
            if done < size:
                raise ConnectionError("The connection was lost.")
        except (OSError, http.client.HTTPException) as error:
            failures += 1
            if isinstance(error, urllib.error.HTTPError) and error.code < 500:
                raise VoiceError(f"Hugging Face did not give a file (error {error.code}). Try again later.") from error
            if failures == TRIES:
                raise VoiceError(
                    "The connection was lost. Nothing is broken. Try again, and the download goes on where it stopped."
                ) from error
            yield done, b""
            time.sleep(failures)


def drop_partials(parts: Iterable[Part]) -> None:
    """Delete half-done downloads that none of `parts` asks for. Only at the start, when nothing is being fetched."""
    wanted = {root() / part.name / "snapshots" / part.revision for part in parts}
    for snapshot in root().glob("models--*/snapshots/*"):
        if snapshot not in wanted and not _files(snapshot.parents[1], snapshot.name):
            shutil.rmtree(snapshot)
    for left in root().rglob("*.reused"):
        left.unlink()


def drop_stale_partials(repo: str) -> None:
    """Delete half-downloaded files that nothing is writing, left in the shared folder by an older Vocula."""
    for partial in Path(SHARED, f"models--{repo.replace('/', '--')}", "blobs").glob("*.incomplete"):
        try:
            if time.time() - partial.stat().st_mtime > STALE_SECONDS:
                partial.unlink()
        except OSError:
            pass  # Someone else finished or removed it.


def free() -> int:
    return shutil.disk_usage(data_dir()).free


def left(parts: Iterable[Part]) -> int:
    """How much space the files that are missing will take."""
    return sum(
        _left(part, file, root() / part.name / "snapshots" / part.revision / file.path)
        for part in parts
        for file in part.files
    )


def _left(part: Part, file: File, target: Path) -> int:
    if _is_here(target, file):
        return 0
    # The Hugging Face library names a large file by its hash. Two versions of a model can have the same size.
    same = (*_kept(part, file), *(path for path in _shared(part, file) if path.resolve().name == file.sha256))
    if file.path.endswith(".safetensors") and any(path.stat().st_dev == data_dir().stat().st_dev for path in same):
        return 0  # It becomes a link.
    partial = target.with_name(f"{target.name}.incomplete")
    return max(0, file.size - partial.stat().st_size) if partial.is_file() else file.size


def contents(parts: tuple[Part, ...]) -> dict[str, list[Path]]:
    """The files of a model on this Mac: of the version in use, of one that is not whole, and of older ones."""
    found: dict[str, list[Path]] = {"model": [], "unfinished": [], "old": []}
    whole = all(folder(part) for part in parts)
    for part in parts:
        home = root() / part.name
        for snapshot in home.glob("snapshots/*"):
            if home.is_symlink() or snapshot.is_symlink():
                continue  # It leads to somewhere that is not Vocula's.
            used = whole and snapshot.name == _revision(home)
            kind = "model" if used else "unfinished" if snapshot.name == part.revision else "old"
            found[kind] += (path for path in snapshot.rglob("*") if not path.is_dir())
    return found


def links() -> Counter:
    """How many of the names of each file are in Vocula's folder. Another program has the others."""
    return Counter((file.st_dev, file.st_ino) for file in _stats(root().glob("models--*/snapshots/**/*")))


def _stats(paths: Iterable[Path]) -> Iterator[os.stat_result]:
    for path in paths:
        with contextlib.suppress(FileNotFoundError):  # A download that is running renames its files.
            if stat.S_ISREG((found := path.lstat()).st_mode):
                yield found


def weigh(paths: Iterable[Path], ours: Counter) -> tuple[int, int, bool]:
    """How large the files are, how much space becomes free without them, and whether another program has them too."""
    files: dict[tuple[int, int], list] = {}
    for file in _stats(paths):
        files.setdefault((file.st_dev, file.st_ino), []).append(file)
    size = sum(names[0].st_size for names in files.values())
    frees = sum(names[0].st_size for names in files.values() if names[0].st_nlink <= len(names))
    return size, frees, any(names[0].st_nlink > ours[key] for key, names in files.items())


def remove(parts: tuple[Part, ...], kinds: Iterable[str]) -> tuple[int, OSError | None]:
    """Delete these kinds of `contents`. Returns the space that is really free now, and what went wrong."""
    found, freed = contents(parts), 0
    try:
        for kind in kinds:
            for path in found[kind]:
                file = path.lstat()
                path.unlink()
                freed += file.st_size if file.st_nlink == 1 else 0
    except OSError as error:
        return freed, error
    for home in (root() / part.name for part in parts if not (root() / part.name).is_symlink()):
        for path in sorted(home.glob("snapshots/**/*"), reverse=True):
            if path.is_dir() and not path.is_symlink() and not any(path.iterdir()):
                path.rmdir()
        for path in home.glob("lists/*.json"):
            if not (home / "snapshots" / path.stem).exists():
                path.unlink()
    return freed, None


def _note(parts: tuple[Part, ...]) -> Path:
    return root() / parts[0].name / "used"


def note_use(parts: tuple[Part, ...], pace: float | None) -> None:
    """Remember that a model was used now, and how many seconds it worked for one second of speech, if that is known."""
    path = _note(parts)
    if pace:
        path.write_text(f"{pace:.2f}")
    else:
        path.touch()


def last_use(parts: tuple[Part, ...]) -> tuple[float | None, float | None]:
    """When a model was last used, and its pace."""
    try:
        return _note(parts).stat().st_mtime, float(_note(parts).read_text() or 0) or None
    except (FileNotFoundError, ValueError):
        return None, None

"""The models on this Mac: getting them one at a time, stopping, removing, and what the Models page shows."""

import os
import threading
import traceback
from concurrent.futures import Future, ThreadPoolExecutor
from dataclasses import dataclass, field

from . import __version__, downloads
from .models import DEFAULT_MODEL, Spec
from .registry import Registry, numbers
from .voices import VoiceError

# Left free by a download: macOS and other programs need some too.
SPARE_BYTES = 1_000_000_000


class Stopped(Exception):
    pass


@dataclass
class Job:
    """A download that was asked for."""

    done: int
    stage: str = "waiting"
    error: str | None = None
    stop: threading.Event = field(default_factory=threading.Event)
    work: Future | None = None

    @property
    def running(self) -> bool:
        return not self.error and not self.stop.is_set() and not (self.work and self.work.done())


def gb(size: float) -> str:
    return f"{size / 1e9:.1f} GB"


def memory_gb() -> int:
    return round(os.sysconf("SC_PHYS_PAGES") * os.sysconf("SC_PAGE_SIZE") / 2**30)


class Shelf:
    def __init__(self, registry: Registry):
        self.registry = registry
        self.lock = threading.Lock()  # Of `jobs`.
        self.jobs: dict[str, Job] = {}
        # One at a time: two would only share the same connection. A second one waits.
        self.worker = ThreadPoolExecutor(max_workers=1, thread_name_prefix="downloads")

    def spec(self, name: str) -> Spec:
        if name not in self.registry.specs:
            raise VoiceError("This version of Vocula does not know that model.")
        return self.registry.specs[name]

    def get(self, name: str) -> None:
        """Fetch a model, or its newer version. Only ever started by a person on this Mac."""
        spec = self.spec(name)
        with self.lock:
            job = self.jobs.get(name)
            if (job and job.running) or self.newest(spec):
                return
            if not spec.offered:
                raise VoiceError(f"{spec.label} is no longer offered.")
            if lack := self.lack(spec):
                raise VoiceError(lack["text"])
            job = self.jobs[name] = Job(done=spec.size - downloads.left(spec.parts))
            job.work = self.worker.submit(self._fetch, spec, job)

    def stop(self, name: str) -> None:
        with self.lock:
            if job := self.jobs.get(name):
                job.stop.set()

    def _fetch(self, spec: Spec, job: Job) -> None:
        def report(stage: str, done: int) -> None:
            if job.stop.is_set():
                raise Stopped
            job.stage, job.done = stage, done

        try:
            if lack := self.lack(spec):  # Another download may have taken the space meanwhile.
                raise VoiceError(lack["text"])
            report(job.stage, job.done)
            downloads.fetch(spec.parts, report)
        except Stopped:
            pass
        except VoiceError as error:
            job.error = str(error)
        except Exception as error:
            traceback.print_exc()
            job.error = f"Could not download {spec.label}: {type(error).__name__}."

    def adopt(self) -> None:
        """Use what was downloaded before this version had its own folder."""
        downloads.adopt(spec.parts for spec in self.registry.specs.values())

    def settle(self, spec: Spec) -> None:
        """Be sure that no download writes a model's files."""
        with self.lock:
            job = self.jobs.get(spec.id)
            if job and job.running:
                raise VoiceError(f"{spec.label} is being downloaded. Stop that first.")
        if job:
            job.work.result()  # It was stopped, but may still have a file open.

    def remove(self, spec: Spec, kinds: list[str]) -> tuple[int, OSError | None]:
        """Delete a model's files of these `downloads.contents`."""
        return downloads.remove(self._own(spec), kinds)

    def _own(self, spec: Spec) -> tuple[downloads.Part, ...]:
        """The parts that no other model on this Mac needs."""
        others = [other for other in self.registry.specs.values() if other.id != spec.id and other.folder()]
        return tuple(part for part in spec.parts if not any(part in other.parts for other in others))

    @staticmethod
    def newest(spec: Spec) -> bool:
        """All of it is here, and at the commit the registry lists."""
        found = [downloads.folder(part) for part in spec.parts]
        return all(path and path.name == part.revision for path, part in zip(found, spec.parts))

    def lack(self, spec: Spec) -> dict | None:
        """What this Mac does not have for a model that is not on it yet."""
        here = memory_gb()
        if spec.memory_gb and spec.memory_gb > here and not spec.folder():
            text = f"Needs a Mac with {spec.memory_gb:g} GB of memory. This one has {here} GB."
            return {"what": "memory", "text": text}
        needs, free = downloads.left(spec.parts), downloads.free()
        if needs + SPARE_BYTES > free:
            spare = "" if needs > free else " and 1 GB to spare"
            return {"what": "space", "text": f"Needs {gb(needs)}{spare}, and {gb(free)} is free."}
        return None

    def state(self, spec: Spec) -> dict:
        job, installed, newest = self.jobs.get(spec.id), bool(spec.folder()), self.newest(spec)
        left = 0 if newest else downloads.left(spec.parts)
        if job and job.running:
            state = job.stage
        elif job and job.error and not newest:
            state = "failed"
        elif not newest and downloads.contents(spec.parts)["unfinished"]:
            state = "stopped"
        else:
            state = "ready" if installed else "missing"
        return {
            "state": state,
            "installed": installed,
            "newest": newest,
            "left": left,
            "done": job.done if job and job.running else spec.size - left,
            "error": job.error if state == "failed" else None,
        }

    def view(self) -> dict:
        """Everything the Models page shows, in the registry's own words."""
        models = []
        for model in self.registry.data["models"]:
            if model["kind"] != "voice":
                continue
            builds = [view for build in model["builds"] if (view := self._build(model, build))]
            if builds:
                models.append({**model, "builds": builds})
        return {
            "free": downloads.free(),
            "app": self.registry.data["app"],
            "methods": self.registry.data["methods"],
            "models": models,
            "downloads": self._rows(),
        }

    def _build(self, model: dict, build: dict) -> dict | None:
        view = {key: value for key, value in build.items() if key != "parts"}
        view["bytes"] = sum(file["bytes"] for part in build["parts"] for file in part["files"])
        spec = self.registry.specs.get(build["id"])
        offered = model["status"] == "offered"
        if not spec:
            if not offered or "mac" not in build["devices"]:
                return None
            newer = numbers(build["needs_vocula"]) > numbers(__version__)
            text = f"Needs Vocula {build['needs_vocula']} or newer." if newer else "Needs a newer Vocula."
            return view | {"state": "missing", "installed": False, "newest": False, "left": view["bytes"], "done": 0,
                           "lack": {"what": "vocula", "text": text}}
        state = self.state(spec)
        if not offered and not state["installed"]:
            return None
        return view | state | {
            "name": spec.label,
            "default": spec.id == DEFAULT_MODEL,
            "words": spec.adapter.needs_transcript,
            "lack": None if state["newest"] else self.lack(spec),
            "pace": downloads.last_use(spec.parts)[1],
        }

    def _rows(self) -> list[dict]:
        """What can be removed, and the space that gives back."""
        rows, ours = [], downloads.links()
        for spec in self.registry.specs.values():
            job = self.jobs.get(spec.id)
            for kind, paths in downloads.contents(self._own(spec)).items():
                size, frees, shared = downloads.weigh(paths, ours)
                if not size or (kind == "unfinished" and job and job.running):
                    continue
                rows.append({
                    "model": spec.id, "kind": kind, "name": spec.label, "listens": spec.adapter.kind == "listening",
                    "bytes": size, "frees": frees, "shared": shared,
                    "used": downloads.last_use(spec.parts)[0] if kind == "model" else None,
                })
        return rows

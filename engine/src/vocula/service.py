"""The one process that holds the model. The Mac app and the MCP server both talk to it."""

import contextlib
import json
import os
import queue
import re
import secrets
import shutil
import tempfile
import threading
import time
import traceback
from concurrent.futures import Future, ThreadPoolExecutor
from http.server import BaseHTTPRequestHandler
from pathlib import Path
from urllib.parse import parse_qs, urlsplit

import soundfile as sf

from . import __version__, audio, downloads
from .models import DEFAULT_MODEL, STT_MODEL, Cancelled, Engine, Spec
from .paths import HOST, PORT, data_dir, token
from .registry import Registry
from .share import QuickServer, Sharing
from .shelf import Shelf
from .voices import Library, VoiceError, detect_language

MAX_BODY = 20 * 1024 * 1024
MAX_TEXT = 8000
# More than four clips are too many to keep in mind.
MAX_COMPARED = 4
IDLE_UNLOAD_SECONDS = 600
STREAM_KEEP_SECONDS = 3600
KEPT_JOBS = 8
HEARTBEAT_SECONDS = 15
# How old the list of models may be when a person opens Models.
LIST_SECONDS = 3600
# A shorter clip says little about the pace of a model.
PACE_SECONDS = 5


class State:
    def __init__(self):
        self.library = Library()
        self.registry = Registry()
        self.shelf = Shelf(self.registry)
        self.engine = Engine()
        # One worker: MLX streams belong to a thread, and two generations would not fit in memory.
        self.worker = ThreadPoolExecutor(max_workers=1)
        self.busy = 0
        self.using: list[str] = []  # Models that must stay until their work is done.
        self.last_used = time.monotonic()
        self.lock = threading.Lock()
        self.sharing = Sharing(lambda secret: make_handler(self, secret, remote=True), self.stop_remote_jobs)
        # Recent named requests, so a phone that went to the background can collect the result.
        self.jobs: dict[str, dict] = {}
        # Stops that came before their request did: a phone can leave right after it started.
        self.early_stops: dict[str, None] = {}

    @property
    def models(self) -> dict[str, Spec]:
        """The models a voice can have. One that is withdrawn stays for a person who already has it."""
        return {
            spec.id: spec
            for spec in self.registry.specs.values()
            if spec.adapter.kind == "voice" and (spec.offered or spec.folder())
        }

    @contextlib.contextmanager
    def hold(self, spec: Spec):
        """Keep a model on this Mac while it works."""
        with self.lock:
            self.using.append(spec.id)
        try:
            yield
        finally:
            with self.lock:
                self.using.remove(spec.id)

    def remove(self, name: str, kinds: list[str]) -> dict:
        """Delete files of a model. The voices it spoke for get another that is here."""
        spec = self.shelf.spec(name)
        self.shelf.settle(spec)
        spoke_for = []
        if spec.folder():
            spoke_for = [voice["id"] for voice in self.library.list() if self.model_of(voice)[0].id == spec.id]
        with self.lock:
            if spec.id in self.using:
                raise VoiceError(f"{spec.label} is in use just now. Try again when that is done.")
            freed, problem = self.shelf.remove(spec, kinds)
        if not spec.folder():
            if spec.id in (self.engine.loaded, STT_MODEL):
                self.worker.submit(self.engine.unload)
            here = [other.id for other in self.models.values() if other.folder()]
            for voice in spoke_for if here else ():
                self.library.set_model(voice, DEFAULT_MODEL if DEFAULT_MODEL in here else here[0])
        return {"freed": freed, "error": problem and f"macOS did not let Vocula remove it: {problem.strerror}."}

    def stt_status(self) -> dict:
        spec = self.registry.specs[STT_MODEL]
        now = self.shelf.state(spec)
        state = {"waiting": "downloading", "checking": "downloading", "stopped": "missing"}.get(now["state"], now["state"])
        return {"state": "ready" if now["installed"] else state, "gb": spec.download_gb, "error": now["error"]}

    def download_stt(self) -> dict:
        """Fetch the speech-to-text model. Only ever started by a person pressing the button."""
        self.shelf.get(STT_MODEL)
        return self.stt_status()

    def model_of(self, voice: dict) -> tuple[Spec, str | None]:
        """The model that speaks for a voice, and what to say if it is not the one chosen for it."""
        spec = self.models.get(voice["model"] or DEFAULT_MODEL)
        if spec:
            return spec, None
        spec = self.named_model(DEFAULT_MODEL)
        return spec, f"The model chosen for {voice['name']} is not available any more, so {spec.label} is used."

    def named_model(self, name) -> Spec:
        models = self.models
        if name not in models:
            raise VoiceError(f"Unknown model. Choose one of: {', '.join(models)}.")
        return models[name]

    def need(self, spec: Spec) -> None:
        """Refuse a model that is not on this Mac. Nobody may be there to see it download."""
        if not spec.folder():
            on_its_way = self.shelf.state(spec)["state"] in ("waiting", "checking", "downloading")
            raise VoiceError(
                f"{spec.label} is still on its way to the Mac. Try again in a while."
                if on_its_way
                else f"{spec.label} is not on the Mac yet. Get it there in Vocula, under Models."
            )

    def set_model(self, voice_id: str, name: str) -> dict:
        return self.library.set_model(voice_id, self.named_model(name).id)

    def _write_down(self, samples, language: str, spec: Spec) -> Future:
        """Queue speech-to-text, in `language` or any that `spec` speaks."""
        listener = self.registry.specs[STT_MODEL]
        return self.worker.submit(self.engine.transcribe, samples, language or None, spec.codes, listener)

    def transcribe(self, wav: bytes, language: str, model: str) -> dict:
        spec = self.named_model(model or DEFAULT_MODEL)
        if language and language not in spec.codes:
            raise VoiceError(f"{spec.label} cannot speak '{language}'.")
        try:
            samples = audio.speech_input(wav)
        except (RuntimeError, ValueError) as error:
            raise VoiceError(f"That file is not readable WAV audio: {error}") from error
        if samples is None:
            return {"text": "", "language": None, "busy": False}  # Silence makes Whisper invent words.
        if self.stt_status()["state"] != "ready":
            raise VoiceError("The speech-to-text model is not downloaded yet.")
        with self.hold(self.registry.specs[STT_MODEL]):
            with self.lock:
                # Never wait behind a long narration: live words are only useful now.
                if self.busy:
                    return {"text": "", "language": None, "busy": True}
                # Queued under the lock, so speech asked for meanwhile lines up behind it.
                task = self._write_down(samples, language, spec)
            text, language = task.result()
        with self.lock:
            self.last_used = time.monotonic()
        return {"text": text, "language": language, "busy": False}

    def upload(self, voice_id: str, wav: bytes, language: str, name: str) -> dict:
        """Takes from an audio file. Their words are written down when the speech model is here."""
        spec, _ = self.model_of(self.library.get(voice_id))
        if language and language not in spec.codes:
            raise VoiceError(f"{spec.label} cannot speak '{language}'.")

        def words(samples, rate):
            samples = audio.to_speech_rate(samples, rate)
            return self._write_down(samples, language, spec).result()

        writes = self.stt_status()["state"] == "ready"
        with self.hold(self.registry.specs[STT_MODEL]):
            added, left_out = self.library.add_upload(voice_id, wav, language, name, words if writes else None)
        with self.lock:
            self.last_used = time.monotonic()
        return {
            "voice": self.library.get(voice_id),
            "added": added,
            "left_out": [{"reason": reason, "count": left_out.count(reason)} for reason in dict.fromkeys(left_out)],
            "words": writes,
        }

    def stop_remote_jobs(self) -> None:
        with self.lock:
            for job in self.jobs.values():
                if job["remote"]:
                    job["stop"].set()

    def stop_job(self, name) -> None:
        """Stop the request under this name, also if it has not started yet."""
        with self.lock:
            if job := self.jobs.get(str(name)):
                job["stop"].set()
            elif re.fullmatch(r"[A-Za-z0-9-]{8,64}", str(name)):
                self.early_stops[str(name)] = None
                for key in list(self.early_stops)[: max(0, len(self.early_stops) - KEPT_JOBS)]:
                    del self.early_stops[key]

    def job(self, name, remote: bool = False) -> dict | None:
        """Start tracking a streamed request under the name its caller chose."""
        if not isinstance(name, str) or not re.fullmatch(r"[A-Za-z0-9-]{8,64}", name):
            return None
        job = {"events": [], "stop": threading.Event(), "remote": remote, "done": False}
        with self.lock:
            if self.early_stops.pop(name, False) is None:
                job["stop"].set()
            self.jobs[name] = job
            # Only finished jobs are forgotten: a running one must stay stoppable.
            finished = [key for key, other in self.jobs.items() if other["done"]]
            for key in finished[: max(0, len(self.jobs) - KEPT_JOBS)]:
                del self.jobs[key]
        return job

    def speak(self, body: dict, emit=None, stop=None) -> dict:
        text = str(body.get("text", "")).strip()
        if not text:
            raise VoiceError("There is no text to speak.")
        if len(text) > MAX_TEXT:
            raise VoiceError(f"Send at most {MAX_TEXT} characters at a time.")
        voice = self.library.get(str(body.get("voice", "")))
        named = str(body.get("model") or "")
        spec, note = (self.named_model(named), None) if named else self.model_of(voice)
        style = str(body.get("style") or "").strip()
        if style and not spec.adapter.styles:
            raise VoiceError(f"{spec.label} does not support style direction.")
        target = self._target(body.get("out_path"), bool(body.get("overwrite")))
        on_chunk = None
        if emit:
            stem = secrets.token_hex(6)

            def on_chunk(index, total, sentence, audio, rate):
                path = data_dir() / "stream" / f"{stem}-{index}.wav"
                path.parent.mkdir(exist_ok=True)
                sf.write(path, audio, rate)
                emit({"event": "audio", "index": index, "total": total, "text": sentence, "path": str(path)})

        pace = spent = None

        # Each request gets its own reference clip, which deleting a take cannot pull away.
        def generate():
            nonlocal pace, spent
            with tempfile.TemporaryDirectory(prefix="reference-", dir=data_dir()) as scratch:
                language = str(body.get("language") or "") or detect_language(text)
                ref, transcript = self.library.reference(voice["id"], language, Path(scratch))
                if spec.adapter.needs_transcript and not transcript:
                    raise VoiceError(f"{spec.label} needs takes with transcripts. Record a guided line.")
                ready, began = self.engine.loaded == spec.id, time.monotonic()
                samples, rate, segments = self.engine.speak(spec, text, str(ref), transcript, style, on_chunk, stop)
                spent = time.monotonic() - began - self.engine.loading
                if ready and len(samples) >= PACE_SECONDS * rate:
                    pace = spent * rate / len(samples)
                return samples, rate, segments

        with self.hold(spec):
            self.need(spec)
            with self.lock:
                self.busy += 1
            try:
                started = time.monotonic()
                samples, rate, segments = self.worker.submit(generate).result()
            finally:
                with self.lock:
                    self.busy -= 1
                    self.last_used = time.monotonic()
            downloads.note_use(spec.parts, pace)

        target.parent.mkdir(parents=True, exist_ok=True)
        sf.write(target, samples, rate)
        return {
            "path": str(target),
            "duration": round(len(samples) / rate, 3),
            "sample_rate": rate,
            "segments": segments,
            "model": spec.id,
            "voice": voice["name"],
            "took_seconds": round(time.monotonic() - started, 1),
            "speaking_seconds": round(spent, 1),
            **({"note": note} if note else {}),
        }

    def compare(self, body: dict, emit, stop=None) -> dict:
        """Say one text with several models, one after another. If one cannot, the others still do."""
        names = body.get("models")
        if not isinstance(names, list) or not 2 <= len(names) <= MAX_COMPARED:
            raise VoiceError(f"Choose 2 to {MAX_COMPARED} models to compare.")
        specs = [self.named_model(name) for name in map(str, names)]
        with contextlib.ExitStack() as held:
            for spec in specs:
                held.enter_context(self.hold(spec))
            for index, spec in enumerate(specs):
                if stop and stop.is_set():
                    raise Cancelled("Cancelled.")
                # Only heard here, so it goes where streamed sentences do, and is deleted like them.
                path = data_dir() / "stream" / f"{secrets.token_hex(6)}.wav"
                try:
                    made = self.speak(body | {"model": spec.id, "out_path": str(path)}, stop=stop)
                except Cancelled:
                    raise
                except Exception as error:
                    if not isinstance(error, VoiceError):
                        traceback.print_exc()
                    emit({"event": "clip", "index": index, "error": str(error)})
                else:
                    emit({"event": "clip", "index": index, "path": made["path"], "took": made["speaking_seconds"]})
        return {}

    @staticmethod
    def _target(out_path, overwrite: bool) -> Path:
        if not out_path:
            name = f"{time.strftime('%Y%m%d-%H%M%S')}-{secrets.token_hex(2)}.wav"
            return data_dir() / "outputs" / name
        path = Path(out_path).expanduser()
        if not path.is_absolute() or path.suffix.lower() != ".wav":
            raise VoiceError("out_path must be an absolute path ending in .wav.")
        if path.exists() and not overwrite:
            raise VoiceError(f"{path} already exists. Pass overwrite to replace it.")
        return path

    def unload_when_idle(self) -> None:
        while True:
            time.sleep(30)
            # Streamed sentences hold the voice; keep them only while a phone may still collect them.
            for clip in (data_dir() / "stream").glob("*.wav"):
                with contextlib.suppress(FileNotFoundError):  # Removed since it was listed.
                    if time.time() - clip.stat().st_mtime > STREAM_KEEP_SECONDS:
                        clip.unlink()
            with self.lock:
                idle = not self.busy and time.monotonic() - self.last_used > IDLE_UNLOAD_SECONDS
            if idle and self.engine.holding:
                self.worker.submit(self.engine.unload)


def models_view(state: State) -> list[dict]:
    return [
        {
            "id": s.id,
            "label": s.label,
            "languages": ", ".join(s.codes),
            "codes": list(s.codes),
            "download_gb": s.download_gb,
            "tested": s.tested,
            "styles": s.adapter.styles,
            "default": s.id == DEFAULT_MODEL,
            "loaded": s.id == state.engine.loaded,
            **state.shelf.state(s),
        }
        for s in state.models.values()
    ]


def forget_encodings(state: State) -> None:
    """Drop cached reference encodings, which would otherwise keep deleted audio in memory."""
    # On the model's thread, after whatever it is speaking now.
    state.worker.submit(state.engine.forget_references)


def remove_leftover_references() -> None:
    """Remove joined clips left by a crash or an older version: they can keep deleted audio."""
    for path in data_dir().glob("reference-*"):
        if path.is_dir():
            shutil.rmtree(path, ignore_errors=True)
        else:
            path.unlink(missing_ok=True)


def route(state: State, method: str, path: str, query: dict, body: bytes):
    def data() -> dict:
        parsed = json.loads(body or b"{}")
        if not isinstance(parsed, dict):
            raise VoiceError("The request body must be a JSON object.")
        return parsed

    library = state.library
    if method == "GET" and path == "/health":
        return {
            "ok": True,
            "version": __version__,
            "loaded": state.engine.loaded,
            "busy": state.busy,
            "progress": state.engine.progress,
        }
    if method == "POST" and path == "/cancel":
        if name := data().get("job"):
            state.stop_job(name)
        else:
            state.engine.cancel.set()
        return {"ok": True}
    if match := re.fullmatch(r"/jobs/([A-Za-z0-9-]+)", path):
        if method == "GET" and (job := state.jobs.get(match[1])):
            return {"events": list(job["events"])}
    if path == "/stt":
        if method == "GET":
            return state.stt_status()
        if method == "POST":
            return state.download_stt()
    if method == "POST" and path == "/transcribe":
        return state.transcribe(body, query.get("language", [""])[0], query.get("model", [""])[0])
    if method == "GET" and path == "/models":
        return models_view(state)
    if path == "/catalogue" and method in ("GET", "POST"):
        if method == "POST":  # A person opened Models.
            state.registry.refresh(LIST_SECONDS)
        return state.shelf.view()
    if match := re.fullmatch(r"/models/([a-z0-9.-]+)(/stop)?", path):
        if method == "POST":
            (state.shelf.stop if match[2] else state.shelf.get)(match[1])
            return state.shelf.view()
        if method == "DELETE" and not match[2]:
            kinds = ["model", "unfinished", "old"]
            return state.remove(match[1], [kind for kind in kinds if kind in query.get("kind", kinds)])
    if method == "GET" and path == "/voices":
        return library.list()
    if method == "POST" and path == "/voices":
        request = data()
        return library.create(str(request.get("name", "")), request.get("consent") is True)
    if method == "POST" and path == "/speak":
        return state.speak(data())
    if match := re.fullmatch(r"/voices/([a-z0-9-]+)", path):
        if method == "DELETE":
            library.delete(match[1])
            forget_encodings(state)
            return {"ok": True}
    if match := re.fullmatch(r"/voices/([a-z0-9-]+)/model", path):
        if method == "POST":
            return state.set_model(match[1], str(data().get("model", "")))
    if match := re.fullmatch(r"/voices/([a-z0-9-]+)/uploads", path):
        if method == "POST":
            return state.upload(match[1], body, query.get("language", [""])[0], query.get("name", [""])[0])
    if match := re.fullmatch(r"/voices/([a-z0-9-]+)/takes", path):
        if method == "POST":
            transcript = query.get("transcript", [""])[0]
            return library.add_take(match[1], body, transcript, query.get("language", [""])[0])
    if match := re.fullmatch(r"/voices/([a-z0-9-]+)/takes/([a-f0-9]{8})", path):
        if method == "POST" and "transcript" in query:
            view = library.set_transcript(match[1], match[2], query["transcript"][0])
            forget_encodings(state)  # Encoded with the old words.
            return view
        if method == "DELETE":
            view = library.delete_take(match[1], match[2])
            forget_encodings(state)
            return view
    return None


def audio_file(path: str) -> Path | None:
    """Resolve a requested clip, only if it is a WAV that Vocula itself stores."""
    wanted, root = Path(path).resolve(), data_dir().resolve()
    stored = any(wanted.is_relative_to(root / folder) for folder in ("voices", "outputs", "stream"))
    return wanted if stored and wanted.suffix == ".wav" and wanted.is_file() else None


def make_handler(state: State, secret: str, port: int = PORT, remote: bool = False):
    """Handler for this Mac, or with `remote` for a paired iPhone, which gets fewer rights."""
    allowed_hosts = {f"127.0.0.1:{port}", f"localhost:{port}"}

    class Handler(BaseHTTPRequestHandler):
        def _reply(self, status: int, payload) -> None:
            content = json.dumps(payload, ensure_ascii=False).encode()
            self.send_response(status)
            self.send_header("Content-Type", "application/json; charset=utf-8")
            self.send_header("Content-Length", str(len(content)))
            self.end_headers()
            self.wfile.write(content)

        def _audio(self, path: str) -> None:
            file = audio_file(path)
            if file is None:
                return self._reply(404, {"error": "No such recording."})
            content = file.read_bytes()
            self.send_response(200)
            self.send_header("Content-Type", "audio/wav")
            self.send_header("Content-Length", str(len(content)))
            self.end_headers()
            self.wfile.write(content)

        def _stream(self, make, body: dict) -> None:
            """Answer /speak or /compare with one JSON line per event while the audio is being made."""
            events: queue.Queue = queue.Queue()
            job = state.job(body.get("job"), remote)

            def emit(event):
                if job:
                    job["events"].append(event)
                events.put(event)

            def work():
                try:
                    emit({"event": "done", **make(body, emit, job and job["stop"])})
                except Exception as error:
                    if not isinstance(error, (VoiceError, Cancelled)):
                        traceback.print_exc()
                    emit({"event": "error", "error": str(error)})
                finally:
                    if job:
                        job["done"] = True

            self.send_response(200)
            self.send_header("Content-Type", "application/x-ndjson")
            self.end_headers()
            threading.Thread(target=work, daemon=True).start()
            try:
                while True:
                    try:
                        event = events.get(timeout=HEARTBEAT_SECONDS)
                    except queue.Empty:
                        # A download sends nothing for minutes: a blank line stops the app giving up.
                        self.wfile.write(b"\n")
                        self.wfile.flush()
                        continue
                    self.wfile.write(json.dumps(event, ensure_ascii=False).encode() + b"\n")
                    self.wfile.flush()
                    if event["event"] in ("done", "error"):
                        return
            except OSError:
                # A phone that went to the background collects the result later.
                # A local listener that left wants nothing: stop working for nobody.
                if not remote:
                    (job["stop"] if job else state.engine.cancel).set()

        def _handle(self) -> None:
            # A web page must never be able to speak in your voice: refuse browser
            # requests (they carry Origin), DNS rebinding (wrong Host) and missing tokens.
            # The iPhone connects by network name over pinned TLS, so only local calls check Host.
            if self.headers.get("Origin") or not (remote or self.headers.get("Host") in allowed_hosts):
                return self._reply(403, {"error": "Forbidden."})
            given = self.headers.get("Authorization", "").encode()
            if not secrets.compare_digest(given, f"Bearer {secret}".encode()):
                return self._reply(401, {"error": "Missing or wrong token."})
            if remote:
                self.server.authenticated(self.connection)
            try:
                length = int(self.headers.get("Content-Length") or 0)
                if not 0 <= length <= MAX_BODY:
                    return self._reply(413, {"error": "That upload is too large."})
                url = urlsplit(self.path)
                content = self.rfile.read(length)
                if self.command == "POST" and url.path in ("/speak", "/compare"):
                    request = json.loads(content or b"{}")
                    if isinstance(request, dict):
                        if remote:  # A phone never chooses where files are written on the Mac.
                            request.pop("out_path", None)
                            request.pop("overwrite", None)
                        if url.path == "/compare":
                            return self._stream(state.compare, request)
                        if request.get("stream"):
                            return self._stream(state.speak, request)
                        content = json.dumps(request).encode()
                query = parse_qs(url.query)
                if self.command == "GET" and url.path == "/audio":
                    return self._audio(query.get("path", [""])[0])
                if remote and url.path == "/cancel" and not json.loads(content or b"{}").get("job"):
                    return self._reply(403, {"error": "A phone can only stop its own request."})
                if remote and url.path == "/stt" and self.command != "GET":
                    return self._reply(403, {"error": "Download the speech model on the Mac."})
                if remote and self.command != "GET" and re.match(r"/(models|catalogue)\b", url.path):
                    return self._reply(403, {"error": "Get and remove models in Vocula on the Mac."})
                if remote and self.command == "POST" and re.fullmatch(r"/voices/[^/]+/model", url.path):
                    state.need(state.named_model(str(json.loads(content or b"{}").get("model", ""))))
                if url.path == "/share":
                    if remote:
                        return self._reply(403, {"error": "Only the Mac can change iPhone access."})
                    if self.command == "POST":
                        wanted = json.loads(content or b"{}").get("enabled") is True
                        return self._reply(200, state.sharing.enable() if wanted else state.sharing.disable())
                    return self._reply(200, state.sharing.status())
                result = route(state, self.command, url.path, query, content)
                if result is None:
                    return self._reply(404, {"error": "Unknown request."})
                self._reply(200, result)
            except (VoiceError, Cancelled, json.JSONDecodeError) as error:
                self._reply(400, {"error": str(error)})
            except Exception as error:
                traceback.print_exc()
                self._reply(500, {"error": f"{type(error).__name__}: {error}"})

        do_GET = do_POST = do_DELETE = _handle

        def log_message(self, format, *args):
            pass

    return Handler


def main() -> None:
    # Model libraries take a folder named like a repository for the model itself. Here there is none.
    os.chdir("/")
    downloads.keep_libraries_offline()
    state = State()
    try:
        server = QuickServer((HOST, PORT), make_handler(state, token(), PORT))
    except OSError:
        return  # Another Vocula service already owns the port.
    remove_leftover_references()
    downloads.drop_partials(part for spec in state.registry.specs.values() for part in spec.parts)
    # Streamed sentences are only needed while they play.
    shutil.rmtree(data_dir() / "stream", ignore_errors=True)
    threading.Thread(target=state.unload_when_idle, daemon=True).start()
    threading.Thread(target=state.registry.keep_fresh, daemon=True).start()
    state.shelf.worker.submit(state.shelf.adopt)
    try:
        state.sharing.resume()
    except Exception:  # iPhone access must never stop the Mac app from working.
        traceback.print_exc()
    server.serve_forever()


if __name__ == "__main__":
    main()

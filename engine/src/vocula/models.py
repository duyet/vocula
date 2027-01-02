"""The code that runs models. What there is to run is in the registry; see registry.py."""

import gc
import re
import threading
import traceback
from collections.abc import Callable
from dataclasses import dataclass
from pathlib import Path

import numpy as np

from .downloads import Part, fetch, folder
from .refcache import cache_reference_encoding
from .voices import VoiceError

MAX_CHUNK_CHARS = 220
PAUSE_SECONDS = 0.25


def _voxcpm2(text: str, ref: str, transcript: str | None, style: str) -> dict:
    kwargs = {"text": text, "ref_audio": ref, "inference_timesteps": 10, "cfg_value": 2.0}
    if style:
        # Style control only works with reference-only cloning: with a transcript the
        # "(style)" prefix would land in the middle of the continuation text.
        kwargs["instruct"] = style
    elif transcript:
        kwargs |= {"prompt_audio": ref, "prompt_text": transcript.rstrip() + " "}
    return kwargs


def _with_transcript(text: str, ref: str, transcript: str | None, style: str) -> dict:
    return {"text": text, "ref_audio": ref, "ref_text": transcript}


def _audio_only(text: str, ref: str, transcript: str | None, style: str) -> dict:
    return {"text": text, "ref_audio": ref, "verbose": False}


@dataclass(frozen=True)
class Adapter:
    """How to run a family of models. The registry can only name one that is here."""

    kind: str = "voice"
    build: Callable[[str, str, str | None, str], dict] | None = None
    styles: bool = False
    needs_transcript: bool = False


ADAPTERS = {
    "voxcpm2": Adapter(build=_voxcpm2, styles=True),
    "qwen3-tts": Adapter(build=_with_transcript, needs_transcript=True),
    "chatterbox": Adapter(build=_audio_only),
    "whisper": Adapter(kind="listening"),
}
DEFAULT_MODEL = "voxcpm2-8bit"
# Turns speech into text for the languages Apple cannot recognise on this Mac.
STT_MODEL = "whisper-large-v3-turbo"


@dataclass(frozen=True)
class Spec:
    """A build of a model that this engine can run, as the registry describes it."""

    id: str
    label: str
    codes: tuple[str, ...]
    parts: tuple[Part, ...]
    adapter: Adapter
    tested: bool
    offered: bool

    @property
    def download_gb(self) -> float:
        return round(sum(part.size for part in self.parts) / 1e9, 1)

    def folder(self) -> Path | None:
        """Where the model is, or None before all of it is here. A library finds the other parts by their names."""
        folders = [folder(part) for part in self.parts]
        return folders[0] if all(folders) else None


def _pieces(sentence: str, limit: int) -> list[str]:
    """Break a sentence over the limit at a comma or space, or mid-word if it has neither."""
    pieces = []
    while len(sentence) > limit:
        head = sentence[:limit]
        breaks = [m.end() for m in re.finditer(r"[,;:，、；：]|\s", head)]
        cut = breaks[-1] if breaks else limit
        pieces.append(sentence[:cut].strip())
        sentence = sentence[cut:].strip()
    return [*pieces, sentence]


def split_text(text: str, limit: int = MAX_CHUNK_CHARS, lead: bool = False) -> list[str]:
    """Break text at sentence ends so long scripts do not drift or run out of memory.

    A sentence over the limit is broken at a comma or space, or mid-word if it has neither.

    With `lead`, the first sentence stays on its own so a listener hears something early.
    """
    chunks: list[str] = []
    for paragraph in filter(None, (p.strip() for p in text.split("\n"))):
        current = ""
        # Chinese and Japanese put no space after a full stop.
        sentences = re.split(r"(?<=[.!?…])\s+|(?<=[。！？])\s*", paragraph)
        for sentence in (p for s in sentences if s for p in _pieces(s, limit)):
            first = lead and not chunks
            # No space after Chinese or Japanese punctuation.
            gap = "" if current.endswith(tuple("。！？，、；：")) else " "
            if current and (first or len(current) + len(gap) + len(sentence) > limit):
                chunks.append(current)
                current = sentence
            else:
                current = f"{current}{gap}{sentence}".strip()
        chunks.append(current)
    return chunks


class Cancelled(Exception):
    pass


class Engine:
    """Holds at most one speech model and one speech-to-text model. Every call must come from the same thread (MLX requirement)."""

    def __init__(self):
        self.loaded: str | None = None
        self.progress: dict | None = None
        self.cancel = threading.Event()
        self._model = None
        self._references = None  # Encoded cloning clips of the loaded model.
        self._stt = None

    @property
    def holding(self) -> bool:
        return self._model is not None or self._stt is not None

    def unload(self) -> None:
        if not self.holding:
            return
        import mlx.core as mx

        self._model, self._references, self.loaded, self._stt = None, None, None, None
        gc.collect()
        mx.clear_cache()

    def forget_references(self) -> None:
        if self._references is not None:
            self._references.clear()

    def _load(self, spec: Spec):
        if self.loaded == spec.id:
            return self._model
        from mlx_audio.tts.utils import load

        self._model, self._references, self.loaded = None, None, None  # Only one speech model; speech-to-text may stay.
        gc.collect()
        self.progress = {"stage": "loading", "model": spec.id}
        if not spec.folder():
            self._download(spec)
        model = load(str(spec.folder()))
        if spec.adapter.build is _voxcpm2:
            self._references = cache_reference_encoding(model)
        self._model, self.loaded = model, spec.id
        return model

    def _download(self, spec: Spec) -> None:
        """Fetch a model, keeping `progress` up to date. Files that finished are not fetched again."""

        def report(stage: str, done: int) -> None:
            self.progress = {
                "stage": stage, "model": spec.id, "gb": spec.download_gb, "done_gb": round(done / 1e9, 2)
            }

        try:
            fetch(spec.parts, report)
        except VoiceError:
            raise
        except Exception as error:
            traceback.print_exc()
            raise VoiceError(
                f"Could not download {spec.label}. Check the internet connection and try again."
            ) from error
        self.progress = {"stage": "loading", "model": spec.id}

    def transcribe(self, samples: np.ndarray, language: str | None, allowed: tuple[str, ...], spec: Spec):
        """Return (text, language) for 16 kHz mono speech. Never downloads."""
        from mlx_audio.stt.models.whisper.audio import N_FRAMES, log_mel_spectrogram, pad_or_trim
        from mlx_audio.stt.utils import load

        if self._stt is None:
            self._stt = load(str(spec.folder()))
        if language is None:
            mel = log_mel_spectrogram(samples, n_mels=self._stt.dims.n_mels)
            _, probs = self._stt.detect_language(pad_or_trim(mel, N_FRAMES, axis=-2))
            # Only languages the voice can speak: never "detect" one that leads nowhere.
            language = max((c for c in allowed if c in probs), key=probs.get)
        result = self._stt.generate(
            samples, language=language, temperature=0.0, condition_on_previous_text=False, verbose=None
        )
        return result.text.strip(), language

    def speak(
        self, spec: Spec, text: str, ref: str, transcript: str | None, style: str, on_chunk=None, stop=None
    ):
        """Return (samples, sample_rate, segments) for the whole text.

        `cancel` stops whatever is running; `stop` is an event that stops only this request.
        """
        self.cancel.clear()
        try:
            return self._speak(spec, text, ref, transcript, style, on_chunk, stop)
        finally:
            self.progress = None

    def _speak(self, spec, text, ref, transcript, style, on_chunk, stop):
        model = self._load(spec)
        pieces, segments, cursor, rate = [], [], 0, None
        chunks = split_text(text, lead=on_chunk is not None)
        for number, chunk in enumerate(chunks, 1):
            if self.cancel.is_set() or (stop and stop.is_set()):
                raise Cancelled("Cancelled.")
            self.progress = {"stage": "speaking", "done": number - 1, "total": len(chunks)}
            results = list(model.generate(**spec.adapter.build(chunk, ref, transcript, style)))
            rate = results[0].sample_rate
            audio = np.concatenate([np.array(r.audio, dtype=np.float32).ravel() for r in results])
            if pieces:
                pause = np.zeros(int(rate * PAUSE_SECONDS), dtype=np.float32)
                pieces.append(pause)
                cursor += len(pause)
            segments.append(
                {"text": chunk, "start": round(cursor / rate, 3), "duration": round(len(audio) / rate, 3)}
            )
            pieces.append(audio)
            cursor += len(audio)
            if on_chunk:
                # Send the pause with the sentence it precedes, so playback needs no timing logic.
                on_chunk(number - 1, len(chunks), chunk, np.concatenate(pieces[-2:] if number > 1 else pieces), rate)
        return np.concatenate(pieces), rate, segments

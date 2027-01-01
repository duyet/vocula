"""The models Vocula can speak with. Adding one means adding a Spec to SPECS."""

import gc
import re
import threading
from collections.abc import Callable
from dataclasses import dataclass

import numpy as np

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
class Spec:
    id: str
    label: str
    repo: str
    download_gb: float
    languages: str
    build: Callable[[str, str, str | None, str], dict]
    tested: bool = False
    styles: bool = False
    needs_transcript: bool = False


SPECS = {
    spec.id: spec
    for spec in [
        Spec("voxcpm2-8bit", "VoxCPM2 8-bit", "mlx-community/VoxCPM2-8bit", 3.2,
             "30 languages incl. Vietnamese", _voxcpm2, tested=True, styles=True),
        Spec("voxcpm2-4bit", "VoxCPM2 4-bit", "mlx-community/VoxCPM2-4bit", 2.3,
             "30 languages incl. Vietnamese", _voxcpm2, styles=True),
        Spec("voxcpm2-bf16", "VoxCPM2 full", "mlx-community/VoxCPM2-bf16", 5.0,
             "30 languages incl. Vietnamese", _voxcpm2, styles=True),
        Spec("qwen3-tts", "Qwen3-TTS 0.6B", "mlx-community/Qwen3-TTS-12Hz-0.6B-Base-bf16", 2.4,
             "10 languages, no Vietnamese", _with_transcript, needs_transcript=True),
        Spec("chatterbox", "Chatterbox", "mlx-community/Chatterbox-TTS-fp16", 2.6,
             "English", _audio_only),
    ]
}
DEFAULT_MODEL = "voxcpm2-8bit"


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
    """Holds at most one model. Every call must come from the same thread (MLX requirement)."""

    def __init__(self):
        self.loaded: str | None = None
        self.progress: dict | None = None
        self.cancel = threading.Event()
        self._model = None

    def unload(self) -> None:
        if self._model is None:
            return
        import mlx.core as mx

        self._model, self.loaded = None, None
        gc.collect()
        mx.clear_cache()

    def _load(self, spec: Spec):
        if self.loaded == spec.id:
            return self._model
        from huggingface_hub import snapshot_download
        from mlx_audio.tts.utils import load

        self.unload()
        self.progress = {"stage": "loading", "model": spec.id}
        try:
            # Offline first: once downloaded, nothing about a generation leaves the Mac.
            model = load(snapshot_download(spec.repo, local_files_only=True))
        except Exception:
            self.progress = {"stage": "downloading", "model": spec.id, "gb": spec.download_gb}
            model = load(snapshot_download(spec.repo))
        self._model, self.loaded = model, spec.id
        return model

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
            results = list(model.generate(**spec.build(chunk, ref, transcript, style)))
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

"""The voice library. A voice is a folder of takes; more takes give a better reference clip."""

import hashlib
import json
import re
import secrets
import shutil
import threading
import time
import unicodedata
from dataclasses import asdict
from pathlib import Path

import numpy as np
import soundfile as sf

from . import audio
from .paths import data_dir

# Measured with VoxCPM2 8-bit: under 5 s the voice sounds clearly less like the speaker, and past
# about 12 s there is no gain, only slower speech. See docs/reference-length.md.
REFERENCE_MIN_SECONDS = 5.0
REFERENCE_TARGET_SECONDS = 12.0
REFERENCE_MAX_SECONDS = 18.0
MAX_TAKE_SECONDS = 60
MAX_UPLOAD_SECONDS = 300  # Also keeps a 24 kHz mono file under the service's upload limit.

_ID = re.compile(r"^[a-z0-9-]{1,64}$")
# Enough to pick reference takes when the caller names no language. Order matters: Japanese
# mixes kana with Chinese characters.
_SCRIPTS = [
    (code, re.compile(pattern))
    for code, pattern in [
        ("ja", "[\u3040-\u30ff]"),
        ("zh", "[\u4e00-\u9fff]"),
        ("ko", "[\uac00-\ud7a3]"),
        ("th", "[\u0e00-\u0e7f]"),
        ("lo", "[\u0e80-\u0eff]"),
        ("km", "[\u1780-\u17ff]"),
        ("my", "[\u1000-\u109f]"),
        ("el", "[\u0370-\u03ff]"),
        ("he", "[\u0590-\u05ff]"),
        ("ar", "[\u0600-\u06ff]"),
        ("hi", "[\u0900-\u097f]"),
        ("ru", "[\u0400-\u04ff]"),
    ]
]
# Letters that French and Portuguese do not use, so "â ê ô" and plain accents are left out.
_VIETNAMESE = re.compile("[ăđơưạảấầẩẫậắằẳẵặẹẻẽếềểễệỉịọỏốồổỗộớờởỡợụủứừửữựỳỵỷỹ]")
# Common words spelled only with the shared letters.
_VIETNAMESE_WORDS = set(
    "chào tôi không xin tên gì hôm yêu ông cô bên cây thân lên trên mình và nhà".split()
)
_CODE = re.compile(r"^[a-z]{2,3}$")


def detect_language(text: str) -> str:
    text = unicodedata.normalize("NFC", text).lower()
    for code, pattern in _SCRIPTS:
        if pattern.search(text):
            return code
    words = set(re.findall(r"\w+", text))
    return "vi" if _VIETNAMESE.search(text) or words & _VIETNAMESE_WORDS else "en"


class VoiceError(Exception):
    """A request the library cannot satisfy. The message is shown to the user."""


def pick_takes(takes: list[dict], language: str) -> list[dict]:
    """Choose what the model will hear: target language first, transcribed first, best score first."""
    usable = [t for t in takes if t["quality"]["issue"] is None]
    usable.sort(
        key=lambda t: (t["language"] != language, not t["transcript"], -t["quality"]["score"])
    )
    chosen, total = [], 0.0
    for take in usable:
        seconds = take["quality"]["seconds"]
        if chosen and total + seconds > REFERENCE_MAX_SECONDS:
            continue
        chosen.append(take)
        total += seconds
        if total >= REFERENCE_TARGET_SECONDS:
            break
    return chosen


class Library:
    def __init__(self, root: Path | None = None):
        self.root = (root or data_dir()) / "voices"
        self.root.mkdir(parents=True, exist_ok=True)
        self._lock = threading.RLock()

    def _folder(self, voice_id: str) -> Path:
        if not _ID.match(voice_id) or not (self.root / voice_id / "voice.json").is_file():
            raise VoiceError(f"No voice with id '{voice_id}'.")
        return self.root / voice_id

    def _load(self, voice_id: str) -> dict:
        return json.loads((self._folder(voice_id) / "voice.json").read_text())

    def _save(self, voice: dict) -> None:
        target = self.root / voice["id"] / "voice.json"
        draft = target.with_suffix(".tmp")
        draft.write_text(json.dumps(voice, ensure_ascii=False, indent=2))
        draft.replace(target)

    def _view(self, voice: dict) -> dict:
        folder = self.root / voice["id"]
        # Language is worked out again, so older takes follow the current detection.
        takes = [
            {
                **t,
                "path": str(folder / t["file"]),
                "language": t["language"] if t.get("chosen") else detect_language(t["transcript"]),
            }
            for t in voice["takes"]
        ]
        usable = [t for t in takes if t["quality"]["issue"] is None]
        return {
            **voice,
            "takes": takes,
            "clean_seconds": round(sum(t["quality"]["seconds"] for t in usable), 1),
            "ready": bool(usable),
            # What the apps mark on their meter: advice, not the test for "ready".
            "min_seconds": REFERENCE_MIN_SECONDS,
            "best_seconds": REFERENCE_TARGET_SECONDS,
            # Nobody has chosen one for this voice: the default speaks.
            "model": voice.get("model"),
            # "" is the choice for a language that has no take of its own.
            "reference": {
                language: [t["id"] for t in pick_takes(takes, language)]
                for language in {"", "en", "vi", *(t["language"] for t in takes)}
            },
        }

    def list(self) -> list[dict]:
        with self._lock:
            ids = sorted(p.parent.name for p in self.root.glob("*/voice.json"))
            return [self._view(self._load(i)) for i in ids]

    def get(self, id_or_name: str) -> dict:
        with self._lock:
            wanted = id_or_name.strip().lower()
            for voice in self.list():
                if wanted in (voice["id"], voice["name"].lower()):
                    return voice
            raise VoiceError(f"No voice called '{id_or_name}'. Record one in the Vocula app first.")

    def create(self, name: str, consent: bool) -> dict:
        name = name.strip()
        if not name:
            raise VoiceError("A voice needs a name.")
        if not consent:
            raise VoiceError("Confirm this is your voice, or that the speaker agreed.")
        with self._lock:
            if any(v["name"].lower() == name.lower() for v in self.list()):
                raise VoiceError(f"A voice called '{name}' already exists.")
            slug = re.sub(r"[^a-z0-9]+", "-", name.lower()).strip("-")[:40] or "voice"
            voice = {
                "id": f"{slug}-{secrets.token_hex(3)}",
                "name": name,
                "created": int(time.time()),
                "consent": True,
                "takes": [],
            }
            (self.root / voice["id"]).mkdir()
            self._save(voice)
            return self._view(voice)

    def set_model(self, voice_id: str, model: str) -> dict:
        with self._lock:
            voice = self._load(voice_id)
            voice["model"] = model
            self._save(voice)
            return self._view(voice)

    def delete(self, voice_id: str) -> None:
        with self._lock:
            shutil.rmtree(self._folder(voice_id))

    def add_take(self, voice_id: str, wav: bytes, transcript: str = "", language: str = "") -> dict:
        samples, rate = self._read(wav, MAX_TAKE_SECONDS, f"Keep each take under {MAX_TAKE_SECONDS} seconds.")
        quality = audio.measure(samples, rate)
        digest = hashlib.sha256(wav).hexdigest()
        return self._store(voice_id, samples, rate, quality, transcript, language, digest)

    def add_upload(self, voice_id: str, wav: bytes, language: str = "", source: str = "", transcribe=None):
        """Cut a recording into takes and keep the ones that pass the checks a recorded take gets.

        `transcribe(samples, rate)` returns (words, language); without it the takes have no words.
        Returns (takes added, why each other piece was left out).
        """
        too_long = f"Add at most {MAX_UPLOAD_SECONDS // 60} minutes of audio at a time."
        samples, rate = self._read(wav, MAX_UPLOAD_SECONDS, too_long)
        self._folder(voice_id)  # Refuse an unknown voice before spending time on the audio.
        noise = audio.noise_floor(samples, rate)
        added, left_out = 0, []
        for piece in audio.split_speech(samples, rate):
            digest = hashlib.sha256(piece.tobytes()).hexdigest()
            with self._lock:
                known = any(take.get("sha256") == digest for take in self._load(voice_id)["takes"])
            if known:
                left_out.append("Already added.")
                continue
            quality = audio.measure(piece, rate, noise)
            if quality.issue:
                left_out.append(quality.issue)
                continue
            words, heard = transcribe(piece, rate) if transcribe else ("", "")
            self._store(voice_id, piece, rate, quality, words, heard or language, digest, source)
            added += 1
        return added, left_out

    def _read(self, wav: bytes, max_seconds: int, too_long: str):
        try:
            return audio.read_wav(wav, max_seconds)
        except audio.TooLong as error:
            raise VoiceError(too_long) from error
        except (RuntimeError, ValueError) as error:
            raise VoiceError(f"That file is not readable WAV audio: {error}") from error

    def _store(self, voice_id, samples, rate, quality, transcript, language, digest, source="") -> dict:
        with self._lock:
            voice = self._load(voice_id)
            for take in voice["takes"]:
                # A retry after a lost answer: keep one copy, listed last as if just added.
                if take.get("sha256") == digest and take["transcript"] == transcript.strip():
                    voice["takes"].remove(take)
                    voice["takes"].append(take)
                    self._save(voice)
                    return self._view(voice)
            take_id = secrets.token_hex(4)
            file = f"{take_id}.wav"
            sf.write(self.root / voice_id / file, audio.trim_silence(samples, rate), rate)
            voice["takes"].append(
                {
                    "id": take_id,
                    "file": file,
                    "sha256": digest,
                    "created": int(time.time()),
                    "transcript": transcript.strip(),
                    "language": language if _CODE.match(language) else detect_language(transcript),
                    **({"chosen": True} if _CODE.match(language) else {}),
                    "quality": asdict(quality),
                    **({"source": source[:80]} if source else {}),
                }
            )
            self._save(voice)
            return self._view(voice)

    def set_transcript(self, voice_id: str, take_id: str, transcript: str) -> dict:
        """Correct what a take says: the model copies a wrong word into the voice."""
        with self._lock:
            voice = self._load(voice_id)
            take = next((t for t in voice["takes"] if t["id"] == take_id), None)
            if take is None:
                raise VoiceError("That take is already gone.")
            take["transcript"] = transcript.strip()
            self._save(voice)
            return self._view(voice)

    def delete_take(self, voice_id: str, take_id: str) -> dict:
        with self._lock:
            voice = self._load(voice_id)
            keep = [t for t in voice["takes"] if t["id"] != take_id]
            if len(keep) == len(voice["takes"]):
                raise VoiceError("That take is already gone.")
            (self.root / voice_id / f"{take_id}.wav").unlink(missing_ok=True)
            voice["takes"] = keep
            self._save(voice)
            return self._view(voice)

    def reference(self, voice_id: str, language: str, out_dir: Path) -> tuple[Path, str | None]:
        """Join the chosen takes into one reference clip.

        The transcript is returned only when every chosen take has one, because a partial
        transcript misleads the model.
        """
        with self._lock:
            voice = self._view(self._load(voice_id))
            chosen = pick_takes(voice["takes"], language)
            if not chosen:
                raise VoiceError(f"'{voice['name']}' has no clean take yet. Record one more line.")

            clips, rate = [], None
            for take in chosen:
                samples, take_rate = sf.read(take["path"], dtype="float32")
                if rate is None:
                    rate = take_rate
                elif take_rate != rate:
                    positions = np.arange(0, len(samples), take_rate / rate)
                    samples = np.interp(positions, np.arange(len(samples)), samples).astype("float32")
                clips += [samples, np.zeros(int(rate * 0.25), dtype="float32")]
            path = out_dir / f"reference-{voice_id}.wav"
            sf.write(path, np.concatenate(clips[:-1]), rate)
            transcripts = [t["transcript"] for t in chosen]
            return path, " ".join(transcripts) if all(transcripts) else None

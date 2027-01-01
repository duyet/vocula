"""Audio measurements used to decide which takes are good enough to clone from."""

import io
from dataclasses import dataclass

import numpy as np
import soundfile as sf

from . import core

FRAME_SECONDS = 0.03
PAD_SECONDS = 0.15
MAX_SPEECH_SECONDS = 75
# Issue codes are shared with core/audio.blood.
ISSUES = [
    None,
    "Too quiet. Move closer to the microphone.",
    "Clipping. Move back or lower the input gain.",
    "Too short. Read the whole line.",
    "Background noise. Try a quieter spot.",
]


@dataclass
class Quality:
    seconds: float
    level_db: float
    snr_db: float
    clipped: float
    score: int
    issue: str | None


def read_wav(data: bytes) -> tuple[np.ndarray, int]:
    """Decode a WAV file to mono float32."""
    samples, rate = sf.read(io.BytesIO(data), dtype="float32", always_2d=True)
    return samples.mean(axis=1), rate


def _frame_db(samples: np.ndarray, rate: int) -> np.ndarray:
    size = max(1, int(rate * FRAME_SECONDS))
    count = len(samples) // size
    if count == 0:
        return np.array([-120.0])
    frames = samples[: count * size].reshape(count, size)
    rms = np.sqrt(np.mean(frames**2, axis=1))
    return 20 * np.log10(np.maximum(rms, 1e-6))


def speech_input(data: bytes) -> np.ndarray | None:
    """A WAV as 16 kHz mono for speech-to-text, or None when nobody spoke."""
    samples, rate = read_wav(data)
    # A tiny stated rate would turn a small file into billions of samples when resampled.
    if rate < 8000 or len(samples) / rate > MAX_SPEECH_SECONDS:
        raise ValueError(f"Send at most {MAX_SPEECH_SECONDS} seconds of audio at 8 kHz or more.")
    present = core.speech_present if core.loaded else _speech_present
    if not present(samples, rate):
        return None
    return resample(samples, rate, 16000)


def _resample(samples: np.ndarray, rate: int, target: int) -> np.ndarray:
    positions = np.arange(0, len(samples), rate / target)
    return np.interp(positions, np.arange(len(samples)), samples).astype("float32")


def resample(samples: np.ndarray, rate: int, target: int) -> np.ndarray:
    """Mono float32 at another rate, by straight lines between the samples."""
    if rate == target:
        return samples.astype("float32")
    return (core.resample if core.loaded else _resample)(samples, rate, target)


def _speech_present(samples: np.ndarray, rate: int) -> bool:
    return not np.percentile(_frame_db(samples, rate), 95) < -45


def _trim_bounds(samples: np.ndarray, rate: int) -> tuple[int, int]:
    db = _frame_db(samples, rate)
    loud = np.flatnonzero(db > max(np.percentile(db, 95) - 30, -55))
    if len(loud) == 0:
        return 0, len(samples)
    size = int(rate * FRAME_SECONDS)
    pad = int(rate * PAD_SECONDS)
    start = max(0, loud[0] * size - pad)
    end = min(len(samples), (loud[-1] + 1) * size + pad)
    return int(start), int(end)


def trim_silence(samples: np.ndarray, rate: int) -> np.ndarray:
    """Cut leading and trailing silence, keeping a short pad so words are not clipped."""
    start, end = (core.trim_bounds if core.loaded else _trim_bounds)(samples, rate)
    return samples[start:end]


def _measure(samples: np.ndarray, rate: int) -> tuple[float, float, float, float, int, int]:
    """Level, signal to noise, clipped share, speech seconds, score and issue code, unrounded."""
    db = _frame_db(samples, rate)
    level = float(np.percentile(db, 90))
    snr = level - float(np.percentile(db, 5))
    clipped = float(np.mean(np.abs(samples) > 0.99)) if len(samples) else 0.0
    start, end = _trim_bounds(samples, rate)
    seconds = (end - start) / rate

    issue = 0
    score = 100
    if level < -42:
        issue, score = 1, score - 60
    elif clipped > 0.001:
        issue, score = 2, score - 50
    elif seconds < 2:
        issue, score = 3, score - 60
    elif snr < 20:
        issue, score = 4, score - 40
    score -= int(max(0, 40 - snr) * 0.5)
    score -= int(max(0, 4 - seconds) * 5 + max(0, seconds - 15) * 2)
    return level, snr, clipped, seconds, max(0, min(100, score)), issue


def measure(samples: np.ndarray, rate: int) -> Quality:
    """Score a raw take from 0 to 100. Measured before trimming, so silence shows the noise floor."""
    level, snr, clipped, seconds, score, issue = (core.measure if core.loaded else _measure)(samples, rate)
    return Quality(
        seconds=round(seconds, 2),
        level_db=round(level, 1),
        snr_db=round(snr, 1),
        clipped=round(clipped, 4),
        score=score,
        issue=ISSUES[issue],
    )

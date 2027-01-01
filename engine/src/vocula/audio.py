"""Audio measurements used to decide which takes are good enough to clone from."""

import io
from dataclasses import dataclass

import numpy as np
import soundfile as sf

FRAME_SECONDS = 0.03
PAD_SECONDS = 0.15
MAX_SPEECH_SECONDS = 75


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
    if np.percentile(_frame_db(samples, rate), 95) < -45:
        return None
    if rate != 16000:
        positions = np.arange(0, len(samples), rate / 16000)
        samples = np.interp(positions, np.arange(len(samples)), samples)
    return samples.astype("float32")


def trim_silence(samples: np.ndarray, rate: int) -> np.ndarray:
    """Cut leading and trailing silence, keeping a short pad so words are not clipped."""
    db = _frame_db(samples, rate)
    loud = np.flatnonzero(db > max(np.percentile(db, 95) - 30, -55))
    if len(loud) == 0:
        return samples
    size = int(rate * FRAME_SECONDS)
    pad = int(rate * PAD_SECONDS)
    start = max(0, loud[0] * size - pad)
    end = min(len(samples), (loud[-1] + 1) * size + pad)
    return samples[start:end]


def measure(samples: np.ndarray, rate: int) -> Quality:
    """Score a raw take from 0 to 100. Measured before trimming, so silence shows the noise floor."""
    db = _frame_db(samples, rate)
    level = float(np.percentile(db, 90))
    snr = level - float(np.percentile(db, 5))
    clipped = float(np.mean(np.abs(samples) > 0.99)) if len(samples) else 0.0
    seconds = len(trim_silence(samples, rate)) / rate

    issue = None
    score = 100
    if level < -42:
        issue, score = "Too quiet. Move closer to the microphone.", score - 60
    elif clipped > 0.001:
        issue, score = "Clipping. Move back or lower the input gain.", score - 50
    elif seconds < 2:
        issue, score = "Too short. Read the whole line.", score - 60
    elif snr < 20:
        issue, score = "Background noise. Try a quieter spot.", score - 40
    score -= int(max(0, 40 - snr) * 0.5)
    score -= int(max(0, 4 - seconds) * 5 + max(0, seconds - 15) * 2)
    return Quality(
        seconds=round(seconds, 2),
        level_db=round(level, 1),
        snr_db=round(snr, 1),
        clipped=round(clipped, 4),
        score=max(0, min(100, score)),
        issue=issue,
    )

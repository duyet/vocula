"""Audio measurements used to decide which takes are good enough to clone from."""

import io
from dataclasses import dataclass

import numpy as np
import soundfile as sf

FRAME_SECONDS = 0.03
PAD_SECONDS = 0.15
MAX_SPEECH_SECONDS = 75
# An uploaded file is cut at pauses into takes of about this long, and never longer.
SPLIT_SECONDS = 10.0
SPLIT_MAX_SECONDS = 12.0
SPLIT_PAUSE_SECONDS = 0.3
# What microphones record at. Outside it, a small file could be resampled into billions of samples.
MIN_RATE, MAX_RATE = 8000, 384_000
# Only WAV: a compressed file of a few MB can decode to gigabytes.
WAV_FORMATS = ("WAV", "WAVEX", "RF64")


class TooLong(ValueError):
    pass


@dataclass
class Quality:
    seconds: float
    level_db: float
    snr_db: float
    clipped: float
    score: int
    issue: str | None


def read_wav(data: bytes, max_seconds: int) -> tuple[np.ndarray, int]:
    """Decode a WAV file to mono float32, refusing it from its header before decoding."""
    with sf.SoundFile(io.BytesIO(data)) as file:
        rate = file.samplerate
        if file.format not in WAV_FORMATS:
            raise ValueError(f"It is {file.format}, not WAV.")
        if not MIN_RATE <= rate <= MAX_RATE:
            raise ValueError(f"Record at {MIN_RATE} to {MAX_RATE} Hz, not {rate} Hz.")
        if file.frames > max_seconds * rate:
            raise TooLong(f"Send at most {max_seconds} seconds of audio.")
        samples = file.read(dtype="float32", always_2d=True)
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
    samples, rate = read_wav(data, MAX_SPEECH_SECONDS)
    db = _frame_db(samples, rate)
    # 0.3 s of sound is speech however long the silence around it; in a short clip, 5% of it.
    if np.count_nonzero(db >= -45) < min(0.3 / FRAME_SECONDS, len(db) * 0.05):
        return None
    return to_speech_rate(samples, rate)


def to_speech_rate(samples: np.ndarray, rate: int) -> np.ndarray:
    """Resample to the 16 kHz the speech-to-text model reads."""
    if rate != 16000:
        positions = np.arange(0, len(samples), rate / 16000)
        samples = np.interp(positions, np.arange(len(samples)), samples)
    return samples.astype("float32")


def _loud(db: np.ndarray) -> np.ndarray:
    """Indexes of the frames that hold speech."""
    return np.flatnonzero(db > max(np.percentile(db, 95) - 30, -55))


def noise_floor(samples: np.ndarray, rate: int) -> float:
    return float(np.percentile(_frame_db(samples, rate), 5))


def split_speech(samples: np.ndarray, rate: int) -> list[np.ndarray]:
    """Cut a long recording at its pauses into pieces that each make a take."""
    db = _frame_db(samples, rate)
    loud = _loud(db)
    if len(loud) == 0:
        return []
    size = int(rate * FRAME_SECONDS)
    seconds = lambda count: int(count / FRAME_SECONDS)  # Seconds as a count of frames.
    longest, wanted = seconds(SPLIT_MAX_SECONDS), seconds(SPLIT_SECONDS)

    # Runs of speech, as [first frame, frame after the last]; short gaps stay inside a run.
    runs = [[loud[0], loud[0] + 1]]
    for frame in loud[1:]:
        if frame - runs[-1][1] < seconds(SPLIT_PAUSE_SECONDS):
            runs[-1][1] = frame + 1
        else:
            runs.append([frame, frame + 1])
    # A run with no pause in it is cut at its quietest moment.
    cut = []
    for start, end in runs:
        while end - start > longest:
            half = start + longest // 2
            quiet = half + int(np.argmin(db[half : start + longest]))
            cut.append([start, quiet])
            start = quiet
        cut.append([start, end])

    pieces = [cut[0]]
    for start, end in cut[1:]:
        first = pieces[-1][0]
        # Join up to the wanted length; a scrap too short to stand alone may reach the longest.
        if end - first <= wanted or (end - start < seconds(2) and end - first <= longest):
            pieces[-1][1] = end
        else:
            pieces.append([start, end])
    pad = int(rate * PAD_SECONDS)
    return [samples[max(0, start * size - pad) : end * size + pad] for start, end in pieces]


def trim_silence(samples: np.ndarray, rate: int) -> np.ndarray:
    """Cut leading and trailing silence, keeping a short pad so words are not clipped."""
    db = _frame_db(samples, rate)
    loud = _loud(db)
    if len(loud) == 0:
        return samples
    size = int(rate * FRAME_SECONDS)
    pad = int(rate * PAD_SECONDS)
    start = max(0, loud[0] * size - pad)
    end = min(len(samples), (loud[-1] + 1) * size + pad)
    return samples[start:end]


def measure(samples: np.ndarray, rate: int, noise_db: float | None = None) -> Quality:
    """Score a raw take from 0 to 100. Measured before trimming, so silence shows the noise floor.

    A piece cut from a longer file has little silence of its own: pass the whole file's floor.
    """
    db = _frame_db(samples, rate)
    level = float(np.percentile(db, 90))
    snr = level - (float(np.percentile(db, 5)) if noise_db is None else noise_db)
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

"""The sums behind the scores. No models here, so the tests run anywhere."""

import math
import re
import unicodedata
from collections import defaultdict
from statistics import mean, stdev

from num2words import num2words
from scipy.stats import t as student

# Two spellings of one word: neither is an error.
_SAME = {"vi": {"ngàn": "nghìn", "lẻ": "linh", "nhăm": "lăm", "mươn": "mươi"}, "en": {}}
# "hòa" and "hoà" are the same word with the tone mark placed by the old or the new rule.
_TONES = {"oà": "òa", "oá": "óa", "oả": "ỏa", "oã": "õa", "oạ": "ọa", "oè": "òe", "oé": "óe", "oẻ": "ỏe",
          "oẽ": "õe", "oẹ": "ọe", "uỳ": "ùy", "uý": "úy", "uỷ": "ủy", "uỹ": "ũy", "uỵ": "ụy"}


def normalise(text: str, language: str) -> str:
    """Only the words that were said: no case, no punctuation, and numbers written out."""
    text = unicodedata.normalize("NFC", text).lower().replace("’", "'")
    if language == "en":
        text = re.sub(r"\$\s?(\d[\d.,]*\d|\d)", r"\1 dollars", text).replace("%", " percent")
        text = re.sub(r"(?<=\d),(?=\d{3}\b)", "", text)
        text = re.sub(r"\b([ap])\.m\.", r"\1m", text)
    else:
        text = text.replace("%", " phần trăm")
        text = re.sub(r"(?<=\d)[.,](?=\d{3}\b)", "", text)
    text = re.sub(r"\d+", lambda m: f" {num2words(int(m[0]), lang=language)} ", text)
    text = re.sub(r"[^\w\s']|_", " ", text)
    words = [_SAME[language].get(w, w) for w in text.replace("'", "").split()]
    if language == "vi":
        words = [w[:-2] + _TONES.get(w[-2:], w[-2:]) for w in words]
    return " ".join(words)


def align(wanted: list[str], heard: list[str]) -> dict:
    """Fewest edits that turn what was heard into what was wanted, and how the end came out."""
    rows = [list(range(len(heard) + 1))]
    for i, want in enumerate(wanted, 1):
        row = [i]
        for j, got in enumerate(heard, 1):
            row.append(min(rows[-1][j] + 1, row[-1] + 1, rows[-1][j - 1] + (want != got)))
        rows.append(row)
    # Words still missing at the end, or still coming, after the best match of the rest.
    missing = min(range(len(wanted) + 1), key=lambda k: (rows[len(wanted) - k][-1], k))
    extra = min(range(len(heard) + 1), key=lambda k: (rows[-1][len(heard) - k], k))
    return {"errors": rows[-1][-1], "total": len(wanted), "missing_end": missing, "extra_end": extra}


def failures(clip: dict, pace: float) -> list[str]:
    """What is wrong with a clip beyond a misread word. `pace` is the real speakers' characters per second."""
    if clip.get("error"):
        return ["error"]
    if clip["speech_seconds"] < 0.3 or not clip["heard"]:
        return ["empty"]
    expected = len(normalise(clip["text"], clip["language"])) / pace
    found = []
    if clip["missing_end"] >= 2 or clip["speech_seconds"] < expected / 2.5:
        found.append("cut off")
    if clip["extra_end"] >= 3 or clip["speech_seconds"] > expected * 2.5:
        found.append("runaway")
    return found


def pace(real: list[dict]) -> float:
    return sum(len(normalise(c["text"], c["language"])) for c in real) / sum(c["speech_seconds"] for c in real)


def by_speaker(clips: list[dict], value) -> dict[str, float]:
    """`value(clips)` for each speaker. Speakers, not clips, are the independent samples."""
    groups = defaultdict(list)
    for clip in clips:
        groups[clip["speaker"]].append(clip)
    return {speaker: value(group) for speaker, group in groups.items()}


def error_rate(clips: list[dict], unit: str = "word") -> float:
    return sum(c[f"{unit}_errors"] for c in clips) / sum(c[f"{unit}_total"] for c in clips)


def average(key: str):
    """The mean of one score. A clip that failed has no score, and is counted as a failure instead."""
    def value(clips: list[dict]) -> float:
        known = [c[key] for c in clips if c.get(key) is not None]
        return mean(known) if known else math.nan
    return value


def interval(values) -> tuple[float, float]:
    """Mean, and half the width of its 95% interval over speakers."""
    values = [v for v in values if not math.isnan(v)]
    if len(values) < 2:
        return (values[0] if values else math.nan), math.nan
    return mean(values), student.ppf(0.975, len(values) - 1) * stdev(values) / math.sqrt(len(values))


def detectable(differences) -> float:
    """The true difference that speakers like these would show as significant 8 times out of 10."""
    n = len(differences)
    if n < 2:
        return math.nan
    return (student.ppf(0.975, n - 1) + student.ppf(0.8, n - 1)) * stdev(differences) / math.sqrt(n)


def compare(clips: list[dict], base: list[dict], value) -> dict:
    """One model against another on the sentences both spoke, paired by speaker."""
    key = lambda c: (c["speaker"], c["text_id"], c["seed"])
    shared = {key(c) for c in clips} & {key(c) for c in base}
    ours, theirs = (by_speaker([c for c in group if key(c) in shared], value) for group in (clips, base))
    differences = [ours[s] - theirs[s] for s in ours if not math.isnan(ours[s] - theirs[s])]
    middle, half = interval(differences)
    return {"difference": middle, "half": half, "detectable": detectable(differences), "speakers": len(differences)}


def seed_noise(clips: list[dict], value) -> float:
    """The smallest difference two models could show here, judged from one model against itself.

    Only chance from the seed is counted. Models also differ in which speakers suit them, so a real
    comparison needs more than this.
    """
    seeds = sorted({c["seed"] for c in clips})
    if len(seeds) < 2:
        return math.nan
    first, second = (by_speaker([c for c in clips if c["seed"] == s], value) for s in seeds[:2])
    differences = [first[s] - second[s] for s in first if s in second and not math.isnan(first[s] - second[s])]
    # A score averages every seed, so it moves less than one seed does against another.
    return detectable(differences) / math.sqrt(len(seeds))

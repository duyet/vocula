"""How the speakers in manifest.json were chosen. Run it only to build a new test set: scores from two sets do not compare.

The rule is fixed in advance: take speakers in the dataset's own order, and keep the first three
women and three men with enough recordings that pass the checks the app makes on a take.
"""

import csv
import hashlib
import io
import json
import urllib.request
from collections import defaultdict

import soundfile as sf

from clips import MANIFEST, _raw, audio, parquet_rows

PER_GENDER = 3
TAKES_SECONDS = 12.5  # A little over the engine's target, so that it has the 12 s it wants.
HELD_OUT = 6

DATASETS = {
    "LibriTTS": {
        "repo": "mythicinfinity/libritts",
        "revision": "35f26bdafa9883b5524f17931216af78632db8eb",
        "licence": "CC BY 4.0",
        "part": "dev-clean",
        "home": "https://www.openslr.org/60/",
    },
    "Common Voice 22 Vietnamese": {
        "repo": "fsicoli/common_voice_22_0",
        "revision": "ae911de250fe9375d08e2daa2105b671d659d446",
        "licence": "CC0 1.0",
        "part": "dev and test",
        "home": "https://commonvoice.mozilla.org/",
    },
}
GENDERS = "https://huggingface.co/datasets/s3prl/librispeech_metadata/raw/main/SPEAKERS.TXT"


def libritts():
    """(speaker, gender, recordings) in file order. A recording's session is its chapter."""
    dataset = DATASETS["LibriTTS"]
    listing = urllib.request.urlopen(GENDERS).read().decode()
    rows = [line.split("|") for line in listing.splitlines() if not line.startswith(";")]
    gender = {row[0].strip(): row[1].strip() for row in rows}
    file = "data/dev.clean/dev.clean-00000-of-00003.parquet"
    url = f"https://huggingface.co/datasets/{dataset['repo']}/resolve/{dataset['revision']}/{file}"
    speakers = defaultdict(list)
    for group in range(20):
        source = f"{file}#{group}"
        for row in parquet_rows(url, group, ["path", "speaker_id", "chapter_id", "text_normalized"]):
            speakers[row["speaker_id"]].append(
                {"id": row["path"].split("/")[-1], "source": source,
                 "session": row["chapter_id"], "text": row["text_normalized"]}
            )
    for speaker, recordings in speakers.items():
        yield gender[speaker], recordings


def common_voice():
    dataset = DATASETS["Common Voice 22 Vietnamese"]
    base = f"https://huggingface.co/datasets/{dataset['repo']}/resolve/{dataset['revision']}"
    for split in ("dev", "test"):
        text = urllib.request.urlopen(f"{base}/transcript/vi/{split}.tsv").read().decode()
        speakers = defaultdict(list)
        labels = defaultdict(set)
        for row in csv.DictReader(io.StringIO(text), delimiter="\t", quoting=csv.QUOTE_NONE):
            # Two words say too little to score.
            if len(row["sentence"].split()) >= 4:
                speakers[row["client_id"]].append(
                    {"id": row["path"], "source": f"audio/vi/{split}/vi_{split}_0.tar",
                     "session": None, "text": row["sentence"]}
                )
            labels[row["client_id"]].add(row["gender"][:1].upper())
        for speaker, recordings in speakers.items():
            yield "".join(labels[speaker] - {""}), recordings


_cache: dict = {}


def check(dataset: str, clip: dict, shortest: float, longest: float) -> dict | None:
    """The clip with its checksum and length, or None if the app would not take it."""
    key = dataset, clip["source"]
    if key not in _cache:
        _cache.clear()  # One part at a time, to stay small.
        _cache[key] = _raw(DATASETS[dataset], clip["source"])
    data = _cache[key][clip["id"]]
    samples, rate = sf.read(io.BytesIO(data), dtype="float32", always_2d=True)
    quality = audio.measure(samples.mean(axis=1), rate)
    if quality.issue or not shortest <= quality.seconds <= longest:
        return None
    return {"id": clip["id"], "source": clip["source"], "sha256": hashlib.sha256(data).hexdigest(),
            "seconds": quality.seconds, "text": clip["text"]}


def choose(dataset: str, recordings: list[dict]) -> tuple[list, list] | None:
    """Takes to clone from, and held-out clips from another session where the dataset has one."""
    takes, total, used = [], 0.0, 0
    session = recordings[0]["session"]
    for used, clip in enumerate(recordings, 1):
        if clip["session"] == session and (take := check(dataset, clip, 2.5, 10)):
            takes.append(take)
            total += take["seconds"]
            if total >= TAKES_SECONDS:
                break
    said = {t["text"] for t in takes}
    rest = [c for c in recordings[used:] if c["text"] not in said]
    if session:
        rest = [c for c in rest if c["session"] != session]
    held_out = []
    for clip in rest:
        if len(held_out) < HELD_OUT and (kept := check(dataset, clip, 2.5, 10)):
            held_out.append(kept)
    return (takes, held_out) if total >= TAKES_SECONDS and len(held_out) == HELD_OUT else None


def main() -> None:
    speakers = []
    for dataset, language, source in [
        ("LibriTTS", "en", libritts()), ("Common Voice 22 Vietnamese", "vi", common_voice()),
    ]:
        chosen = defaultdict(list)
        for gender, recordings in source:
            if gender in ("F", "M") and len(chosen[gender]) < PER_GENDER and (picked := choose(dataset, recordings)):
                name = f"{language}-{gender.lower()}{len(chosen[gender]) + 1}"
                print(name, [t["seconds"] for t in picked[0]], [t["seconds"] for t in picked[1]], flush=True)
                chosen[gender].append({"name": name, "language": language, "gender": gender, "dataset": dataset,
                                       "takes": picked[0], "held_out": picked[1]})
            if all(len(chosen[g]) == PER_GENDER for g in "FM"):
                break
        # Women and men in turn, so a run that is cut short still has both.
        speakers += [s for pair in zip(chosen["F"], chosen["M"], strict=True) for s in pair]
    english, vietnamese = ([s for s in speakers if s["language"] == code] for code in ("en", "vi"))
    speakers = [s for pair in zip(english, vietnamese, strict=True) for s in pair]
    MANIFEST.write_text(json.dumps({"datasets": DATASETS, "speakers": speakers}, ensure_ascii=False, indent=1) + "\n")


if __name__ == "__main__":
    main()

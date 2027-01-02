"""The real recordings behind the benchmark: who they are, and how to fetch only those clips."""

import hashlib
import io
import json
import sys
import tarfile
from collections import defaultdict
from pathlib import Path

import numpy as np
import soundfile as sf

HERE = Path(__file__).resolve().parent
DATA = HERE / "data"
MANIFEST = HERE / "manifest.json"
# The engine's own audio checks. They need only numpy and soundfile, so they work without MLX.
sys.path.insert(0, str(HERE.parent / "engine" / "src"))

from vocula import audio  # noqa: E402
from vocula.voices import Library  # noqa: E402

SCORING_RATE = 16000


def manifest() -> dict:
    return json.loads(MANIFEST.read_text())


def parquet_rows(url: str, group: int, columns: list[str]) -> list[dict]:
    """One row group of a remote Parquet file, without fetching the rest of it."""
    import fsspec
    import pyarrow.parquet as pq

    with fsspec.open(url, block_size=2**20).open() as file:
        return pq.ParquetFile(file).read_row_group(group, columns=columns).to_pylist()


def tar_members(repo: str, revision: str, file: str) -> dict[str, bytes]:
    from huggingface_hub import hf_hub_download

    path = hf_hub_download(repo, file, repo_type="dataset", revision=revision)
    with tarfile.open(path) as tar:
        return {Path(m.name).name: tar.extractfile(m).read() for m in tar if m.isfile()}


def _raw(dataset: dict, source: str) -> dict[str, bytes]:
    """Every clip in one part of a dataset, by name. A part is a tar, or a Parquet file and row group."""
    if source.endswith(".tar"):
        return tar_members(dataset["repo"], dataset["revision"], source)
    file, group = source.split("#")
    url = f"https://huggingface.co/datasets/{dataset['repo']}/resolve/{dataset['revision']}/{file}"
    return {row["path"].split("/")[-1]: row["audio"]["bytes"] for row in parquet_rows(url, int(group), ["audio", "path"])}


def fetch() -> None:
    """Put every clip of the manifest in `data/` as WAV, checked against its checksum."""
    plan = manifest()
    wanted = defaultdict(list)
    for speaker in plan["speakers"]:
        for clip in speaker["takes"] + speaker["held_out"]:
            if not wav_path(clip).exists():
                wanted[speaker["dataset"], clip["source"]].append(clip)
    DATA.mkdir(exist_ok=True)
    for (name, source), clips in wanted.items():
        print(f"Fetching {len(clips)} clips of {name} ({source})", flush=True)
        raw = _raw(plan["datasets"][name], source)
        for clip in clips:
            data = raw[clip["id"]]
            if hashlib.sha256(data).hexdigest() != clip["sha256"]:
                raise SystemExit(f"{clip['id']} is not the recording this benchmark was built on.")
            samples, rate = sf.read(io.BytesIO(data), dtype="float32", always_2d=True)
            draft = wav_path(clip).with_suffix(".tmp")
            sf.write(draft, samples.mean(axis=1), rate, format="WAV")
            draft.replace(wav_path(clip))  # So an interrupted fetch leaves no half file.


def wav_path(clip: dict) -> Path:
    return DATA / f"{Path(clip['id']).stem}.wav"


def references(speakers: list[dict], folder: Path) -> list[tuple[Path, str | None]]:
    """Each speaker's reference clip and its words, chosen and joined by the engine as for a person's voice."""
    # A library of its own: the owner's voices are never touched. These speakers agreed by licence.
    library = Library(folder / "voices")
    found = []
    for speaker in speakers:
        voice = library.create(speaker["name"], consent=True)["id"]
        for take in speaker["takes"]:
            library.add_take(voice, wav_path(take).read_bytes(), take["text"], speaker["language"])
        found.append(library.reference(voice, speaker["language"], folder))
    return found


def load(path: Path) -> np.ndarray:
    """A clip as the scorers want it: 16 kHz mono, no silence at the ends."""
    from scipy.signal import resample_poly

    samples, rate = sf.read(path, dtype="float32", always_2d=True)
    samples = samples.mean(axis=1)
    samples = audio.trim_silence(samples, rate)
    return resample_poly(samples, SCORING_RATE, rate).astype("float32") if rate != SCORING_RATE else samples


if __name__ == "__main__":
    fetch()

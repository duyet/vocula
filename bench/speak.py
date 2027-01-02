"""Speak the benchmark's sentences with one model, through the engine, and time it.

Runs in the engine's own locked environment, so what is measured is what the app ships:
    uv run --project engine bench/speak.py voxcpm2-8bit bench/runs
"""

import argparse
import ctypes
import json
import os
import re
import subprocess
import tempfile
import time
import traceback
from importlib.metadata import version
from pathlib import Path

import mlx.core as mx
import numpy as np
import soundfile as sf
from candidates import CANDIDATES
from clips import HERE, manifest, references
from huggingface_hub import HfApi
from huggingface_hub.constants import HF_HUB_CACHE
from sentences import SEEDS, SENTENCES, clip_file, method, planned

from vocula.models import SPECS, Engine, Spec

# The reference goes to the model without its words, as the engine does when a take has none or a
# style is set.
NO_TRANSCRIPT = "+no-transcript"


def find_spec(name: str) -> Spec:
    specs = SPECS | {c.id: c for c in CANDIDATES}
    if name not in specs:
        raise SystemExit(f"Unknown model '{name}'. Choose one of: {', '.join(specs)}.")
    return specs[name]


def sysctl(name: str) -> str:
    return subprocess.run(["sysctl", "-n", name], capture_output=True, text=True).stdout.strip()


def machine() -> dict:
    return {
        "chip": sysctl("machdep.cpu.brand_string"),
        "cores": int(sysctl("hw.ncpu")),
        "memory_gb": round(int(sysctl("hw.memsize")) / 2**30),
        "virtual": sysctl("kern.hv_vmm_present") == "1",
        "macos": sysctl("kern.osproductversion"),
    }


def peak_footprint_gb() -> float | None:
    """The most memory this process ever held, GPU memory included, as Activity Monitor counts it."""
    # struct rusage_info_v4: a 16-byte id, then 64-bit counters. ri_lifetime_max_phys_footprint is the 29th.
    buffer = (ctypes.c_uint64 * 64)()
    if ctypes.CDLL("/usr/lib/libproc.dylib").proc_pid_rusage(os.getpid(), 4, ctypes.byref(buffer)) != 0:
        return None
    return round(buffer[2 + 28] / 1e9, 2)


def folder_gb(folder: Path) -> float:
    return sum(f.stat().st_size for f in folder.rglob("*") if f.is_file()) / 1e9


def cached_repos() -> set[Path]:
    return set(Path(HF_HUB_CACHE).glob("models--*"))


def download(engine: Engine, spec: Spec) -> Path:
    # Downloads from package hosts fail now and then.
    for attempt in range(3):
        try:
            return Path(engine._download(spec))
        except Exception:
            if attempt == 2:
                raise
            time.sleep(20 * (attempt + 1))


def licence(repo: str) -> str:
    try:
        return HfApi().model_info(repo).card_data.license or "not stated"
    except Exception:
        return "not stated"


def main() -> None:
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("model", help=f"a model id; add {NO_TRANSCRIPT} to clone from the sound alone")
    parser.add_argument("out", type=Path)
    parser.add_argument("--max-minutes", type=float, default=1e9, help="stop early, keeping what is done")
    args = parser.parse_args()

    spec = find_spec(args.model.removesuffix(NO_TRANSCRIPT))
    with_words = not args.model.endswith(NO_TRANSCRIPT)
    if spec.needs_transcript and not with_words:
        raise SystemExit(f"{spec.label} cannot clone without a transcript.")
    languages = [code for code in SENTENCES if code in spec.codes]
    speakers = [s for s in manifest()["speakers"] if s["language"] in languages]
    hardware = machine()
    slug = re.sub(r"[^a-z0-9]+", "-", f"{hardware['chip']} {hardware['memory_gb']}gb".lower()).strip("-")
    run = args.out / f"{args.model}--{slug}--{time.strftime('%Y%m%d-%H%M', time.gmtime())}"
    run.mkdir(parents=True)

    engine = Engine()
    had = cached_repos()
    folder = download(engine, spec)
    size = folder_gb(folder)
    mx.reset_peak_memory()
    started = time.perf_counter()
    engine._load(spec)
    load_seconds = time.perf_counter() - started
    extra = {p.name: round(folder_gb(p / "blobs"), 2) for p in cached_repos() - had
             if p.name != f"models--{spec.repo.replace('/', '--')}"}

    report = {
        "model": args.model,
        "label": spec.label + ("" if with_words else ", no transcript"),
        "repo": spec.repo,
        "revision": folder.name,
        "licence": licence(spec.repo),
        "date": time.strftime("%Y-%m-%d", time.gmtime()),
        "commit": subprocess.run(["git", "rev-parse", "HEAD"], cwd=HERE, capture_output=True, text=True).stdout.strip(),
        "runtime": f"mlx-audio {version('mlx-audio')}, mlx {version('mlx')}",
        "method": method(),
        "machine": hardware,
        "languages": languages,
        "download_gb": round(size, 2),
        "extra_downloads_gb": extra,
        "load_seconds": round(load_seconds, 2),
        "planned": planned(speakers),
        "clips": [],
    }

    with tempfile.TemporaryDirectory() as scratch:
        for speaker, (ref, transcript) in zip(speakers, references(speakers, Path(scratch)), strict=True):
            # One voice at a time, as a person uses the app: its reference is encoded once.
            for seed in SEEDS:
                for text_id, text in SENTENCES[speaker["language"]].items():
                    if (time.perf_counter() - started) / 60 > args.max_minutes:
                        print(f"Stopped after {args.max_minutes:g} minutes", flush=True)
                        return
                    # score.py adds what follows from these three.
                    clip = {"speaker": speaker["name"], "text_id": text_id, "seed": seed}
                    speak(engine, spec, clip, text, str(ref), transcript if with_words else None, run)
                    report["clips"].append(clip)
                    report["peak_mlx_gb"] = round(mx.get_peak_memory() / 1e9, 2)
                    report["peak_process_gb"] = peak_footprint_gb()
                    # After every clip, so a crash or a timeout keeps what was done.
                    (run / "speak.json").write_text(json.dumps(report, ensure_ascii=False, indent=1))


def speak(engine: Engine, spec: Spec, clip: dict, text: str, ref: str, transcript: str | None, run: Path) -> None:
    """One sentence, as the service asks for it. Writes the audio, and adds the times to `clip`."""
    first = []
    mx.random.seed(clip["seed"])
    np.random.seed(clip["seed"])
    started = time.perf_counter()
    try:
        samples, rate, _ = engine.speak(
            spec, text, ref, transcript, "", on_chunk=lambda *_: first.append(time.perf_counter() - started)
        )
    except Exception as error:
        traceback.print_exc()
        clip["error"] = f"{type(error).__name__}: {error}"[:300]
        return
    clip["compute_seconds"] = round(time.perf_counter() - started, 2)
    clip["first_audio_seconds"] = round(first[0], 2)
    file = clip_file(clip)
    sf.write(run / file, samples, rate)
    print(f"{file}: {len(samples) / rate:.1f} s of speech in {clip['compute_seconds']} s", flush=True)


if __name__ == "__main__":
    main()

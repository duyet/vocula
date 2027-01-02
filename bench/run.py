"""Measure one model and write its scores to results/.

    uv run --project bench bench/run.py voxcpm2-8bit      # speak and score, on an Apple Silicon Mac
    uv run --project bench bench/run.py --score bench/runs/*    # only score clips made elsewhere
    uv run --project bench bench/run.py --export jobs     # what a runtime outside the engine has to speak
"""

import argparse
import json
import os
import subprocess
import tempfile
from pathlib import Path

from clips import HERE, fetch, manifest, references
from score import score
from sentences import SEEDS, SENTENCES, clip_file


def export(folder: Path) -> None:
    """Write the references the engine would use, and every sentence to speak with them."""
    folder.mkdir(parents=True)
    speakers = manifest()["speakers"]
    jobs = []
    with tempfile.TemporaryDirectory() as scratch:
        for speaker, (ref, words) in zip(speakers, references(speakers, Path(scratch)), strict=True):
            (folder / f"{speaker['name']}.wav").write_bytes(ref.read_bytes())
            jobs += [{"speaker": speaker["name"], "language": speaker["language"], "reference": f"{speaker['name']}.wav",
                      "reference_text": words, "text_id": text_id, "text": text, "seed": seed}
                     for seed in SEEDS for text_id, text in SENTENCES[speaker["language"]].items()]
    for job in jobs:
        job["file"] = clip_file(job)
    (folder / "jobs.json").write_text(json.dumps(jobs, ensure_ascii=False, indent=1))


def main() -> None:
    parser = argparse.ArgumentParser(description=__doc__, formatter_class=argparse.RawDescriptionHelpFormatter)
    parser.add_argument("model", nargs="?")
    parser.add_argument("--score", type=Path, nargs="+", metavar="RUN", help="score these folders of clips")
    parser.add_argument("--export", type=Path, metavar="FOLDER", help="write the references and sentences there")
    parser.add_argument("--speak-only", action="store_true", help="leave the scoring to another machine")
    parser.add_argument("--max-minutes", default="1e9", help="stop speaking early, keeping what is done")
    args = parser.parse_args()
    if sum(map(bool, (args.model, args.score, args.export))) != 1:
        parser.error("give a model, --score or --export")

    fetch()
    if args.export:
        export(args.export)
        return
    runs = args.score
    if args.model:
        folder = HERE / "runs"
        before = set(folder.glob("*/speak.json"))
        # A process of its own, in the engine's environment: its peak memory is the model's alone.
        env = {k: v for k, v in os.environ.items() if k != "VIRTUAL_ENV"}
        subprocess.run(
            ["uv", "run", "--locked", "--project", str(HERE.parent / "engine"), str(HERE / "speak.py"),
             args.model, str(folder), "--max-minutes", args.max_minutes],
            check=True, env=env,
        )
        runs = [made.parent for made in set(folder.glob("*/speak.json")) - before]
    for run in [r for r in runs if not (r / "speak.json").exists()]:
        print(f"{run.name} stopped before its first clip, so it has no scores.")
        runs.remove(run)
    if not runs:
        raise SystemExit("Nothing was spoken.")
    if not args.speak_only:
        print("Wrote", *score(runs))


if __name__ == "__main__":
    main()

"""Build docs/voice-models.md from every result in results/. Sums are redone from the clips each time."""

import json
import math
from collections import Counter
from statistics import median

from clips import HERE
from scoring import average, by_speaker, compare, error_rate, failures, interval, pace, seed_noise

OUT = HERE.parent / "docs" / "voice-models.md"
BASELINE = "voxcpm2-8bit"
LANGUAGES = {"en": "English", "vi": "Vietnamese"}

words = error_rate
letters = lambda clips: error_rate(clips, "char")
similarity = average("similarity")
naturalness = average("mos")


def number(value, digits=2) -> str:
    return "–" if value is None or math.isnan(value) else f"{value:.{digits}f}"


def percent(value) -> str:
    return "–" if math.isnan(value) else f"{100 * value:.1f}%"


def table(head: list[str], rows: list[list[str]]) -> str:
    return "\n".join("| " + " | ".join(row) + " |" for row in [head, ["---"] * len(head), *rows])


def spread(clips, value, show) -> str:
    """The mean over speakers, give or take its 95% interval."""
    middle, half = interval(by_speaker(clips, value).values())
    return show(middle) if math.isnan(half) else f"{show(middle)} ± {show(half)}"


def quality_rows(results: list[dict], language: str) -> list[list[str]]:
    real = next(r for r in results if language in r["languages"])["real"]
    real = [c for c in real if c["language"] == language]
    rows = [
        ["*Real recordings*", percent(words(real)), percent(letters(real)), spread(real, similarity, number),
         number(min(c["similarity"] for c in real)), spread(real, naturalness, number), "–", str(len(real))],
        ["*Other real speakers*", "–", "–", spread(real, average("other_speakers"), number), "–", "–", "–", "–"],
    ]
    speed = pace(real)
    for result in results:
        clips = [c for c in result["clips"] if c["language"] == language]
        if not clips:
            continue
        scores = [c["similarity"] for c in clips if c.get("similarity") is not None]
        kinds = Counter(f for c in clips for f in failures(c, speed))
        failed = sum(bool(failures(c, speed)) for c in clips)
        rows.append([
            result["label"], percent(words(clips)), percent(letters(clips)), spread(clips, similarity, number),
            number(min(scores, default=math.nan)), spread(clips, naturalness, number),
            f"{failed} ({', '.join(f'{k} {n}' for k, n in kinds.items())})" if failed else "0",
            f"{len(clips)}" + (" (cut short)" if len(result["clips"]) < result["planned"] else ""),
        ])
    return rows


def difference_rows(results: list[dict], language: str) -> list[list[str]]:
    base = next((r for r in results if r["model"] == BASELINE), None)
    rows = []
    for result in results:
        ours = [c for c in result["clips"] if c["language"] == language]
        if not base or result is base or not ours:
            continue
        row = [result["label"]]
        for value, show in ((similarity, number), (words, percent)):
            found = compare(ours, [c for c in base["clips"] if c["language"] == language], value)
            clear = abs(found["difference"]) > found["half"]
            row += [f"{'+' if found['difference'] > 0 else ''}{show(found['difference'])} ± {show(found['half'])}"
                    + (" **clear**" if clear else ""), show(found["detectable"])]
        rows.append(row)
    return rows


def cost_row(result: dict) -> list[str]:
    spoken = [c for c in result["clips"] if c.get("compute_seconds")]
    rate = lambda c: c["compute_seconds"] / c["audio_seconds"]
    pick = lambda state: [c for c in spoken if c["state"] == state]
    warm, new, cold = pick("warm"), pick("new voice"), pick("cold")
    middle = lambda values, digits=2: number(median(values), digits) if values else "–"
    first = lambda clips: middle([c["first_audio_seconds"] for c in clips if c.get("first_audio_seconds")], 1)
    machine = result["machine"]
    extra = sum(result.get("extra_downloads_gb", {}).values())
    return [
        result["label"],
        result["runtime"],
        f"{machine['chip']}, {machine['memory_gb']} GB" + (", virtual" if machine.get("virtual") else ""),
        f"{result['download_gb']:.1f} GB" + (f" + {extra:.1f}" if extra else ""),
        f"{number(result.get('load_seconds'), 1)} s", f"{first(cold)} s", f"{first(warm)} s",
        middle([rate(c) for c in new]), middle([rate(c) for c in warm]),
        number(max((rate(c) for c in spoken), default=math.nan)),
        f"{number(result.get('peak_mlx_gb'), 1)} GB", f"{number(result.get('peak_process_gb'), 1)} GB",
        result["date"],
    ]


def build(results: list[dict]) -> str:
    """`results` is newest first."""
    # Scores compare only when the sentences, the speakers and the scorers are the same.
    same = lambda r: (r["method"], {k: v for k, v in r["scorers"].items() if k != "versions"})
    comparable = [r for r in results if same(r) == same(results[0])]
    quality, cost = {}, {}
    for result in comparable:
        quality.setdefault(result["model"], result)
    for result in results:
        cost.setdefault((result["model"], json.dumps(result["machine"])), result)
    # The baseline first, then by name.
    quality = sorted(quality.values(), key=lambda r: (r["model"] != BASELINE, r["model"]))
    newest = results[0]

    parts = ["# Voice models compared",
             "Made by `bench/report.py` from the files in `bench/results/`: do not edit it by hand. "
             "[voice-bench.md](voice-bench.md) says how the numbers are made, how to add a model, and what they cannot tell.",
             "## Words, likeness and sound",
             "These carry over to any Mac. Errors: lower is better. Similarity and naturalness: higher is better. "
             "The real recordings are the ceiling: their errors are the scorer's own. ± is the 95% interval over speakers."]
    for code, language in LANGUAGES.items():
        if not any(code in r["languages"] for r in quality):
            continue
        parts += [f"### {language}",
                  table(["Model", "Word errors", "Character errors", "Similarity to the speaker", "Worst clip",
                         "Naturalness (1–5)", "Failures", "Clips"], quality_rows(quality, code))]
        if rows := difference_rows(quality, code):
            parts += [f"Against `{BASELINE}`, same sentences and speakers. *Clear* means that the 95% interval leaves out "
                      "zero. *Could detect* is the true difference that this test would find 8 times out of 10: "
                      "treat anything smaller as a tie.",
                      table(["Model", "Similarity", "Could detect", "Word errors", "Could detect"], rows)]
        noise = next(r for r in quality if code in r["languages"])
        clips = [c for c in noise["clips"] if c["language"] == code]
        parts.append(f"Chance alone (one seed against another, {noise['label']}) already hides differences under "
                     f"{number(seed_noise(clips, similarity), 3)} in similarity and "
                     f"{percent(seed_noise(clips, words))} in word errors.")
    parts += ["## Cost",
              "Size and memory carry over. **Speed does not carry over from a virtual machine**: use only rows from a real Mac. "
              "Compute is seconds of work for one second of speech; under 1 is faster than real time.",
              table(["Model", "Runtime", "Machine", "Download", "Load", "First audio, cold", "First audio, warm",
                     "Compute, new voice", "Compute, warm", "Compute, worst", "Peak memory, MLX", "Peak memory, process",
                     "Date"], [cost_row(r) for r in sorted(cost.values(), key=lambda r: (r["model"] != BASELINE, r["model"]))])]
    parts += ["## Licences",
              table(["What", "Where", "Licence"],
                    [[r["label"], f"[{r['repo']}](https://huggingface.co/{r['repo']})", r["licence"]] for r in quality]
                    + [[f"{name}, {d['part']}", f"[{d['repo']}](https://huggingface.co/datasets/{d['repo']}), "
                        f"[home]({d['home']})", d["licence"]] for name, d in all_datasets(quality).items()]
                    + [[f"Scorer: {name}", f"[{s['repo']}](https://huggingface.co/{s['repo']})", s["licence"]]
                       for name, s in newest["scorers"].items() if name != "versions"])]
    if old := [r for r in results if r not in comparable]:
        names = ", ".join(f"{r['model']} ({r['date']})" for r in old)
        parts += ["## Not compared", f"Made with other sentences, speakers or scorers: {names}."]
    return "\n\n".join(parts) + "\n"


def all_datasets(results: list[dict]) -> dict:
    return {name: d for r in results for name, d in r["datasets"].items()}


def main() -> None:
    files = (HERE / "results").glob("*.json")
    # The time of a run ends its file name.
    results = [json.loads(f.read_text()) for f in sorted(files, key=lambda f: f.stem[-13:], reverse=True)]
    if not results:
        raise SystemExit("No results yet. Run bench/run.py first.")
    OUT.write_text(build(results))
    print(f"Wrote {OUT}")


if __name__ == "__main__":
    main()

"""Score the clips of a run, and the real recordings beside them, on the CPU.

Nothing here uses MLX or the engine's own speech-to-text: the scorers must stay the same while the
engine changes, or old results could not be compared with new ones.
"""

import json
from importlib.metadata import version
from pathlib import Path

import numpy as np
import soundfile as sf

from clips import HERE, SCORING_RATE, load, manifest, wav_path
from scoring import align, normalise
from sentences import SENTENCES, clip_file, method, planned

RESULTS = HERE / "results"
SCORERS = {
    "words, en": {"repo": "deepdml/faster-whisper-large-v3-turbo-ct2", "licence": "MIT",
                  "revision": "4df90f75321148c3a29a9e2351b7ddf8f5b115a8"},
    # VinAI's PhoWhisper-large, converted. On the real Vietnamese clips it gets 10% of the words wrong,
    # and Whisper turbo 16%.
    "words, vi": {"repo": "diepho/PhoWhisper-large-ct2", "licence": "BSD-3-Clause",
                  "revision": "204347e21af9302cf8c5bb6dd8927598716ed267"},
    "speaker": {"repo": "Wespeaker/wespeaker-voxceleb-resnet34-LM", "licence": "CC BY 4.0",
                "revision": "f0c48c298fd835726c27956a5d617bad7115627e", "file": "voxceleb_resnet34_LM.onnx"},
    "naturalness": {"repo": "OpenVoiceOS-Model-Exports/utmos-onnx", "licence": "MIT",
                    "revision": "417c324a2fbdaea0ed5db3c719ff108e18b8f019", "file": "utmos22_strong.onnx"},
}


class Scorers:
    def __init__(self, languages: list[str]):
        import onnxruntime
        from faster_whisper import WhisperModel
        from huggingface_hub import hf_hub_download, snapshot_download

        def session(scorer):
            path = hf_hub_download(scorer["repo"], scorer["file"], revision=scorer["revision"])
            return onnxruntime.InferenceSession(path, providers=["CPUExecutionProvider"])

        def whisper(scorer):
            folder = snapshot_download(scorer["repo"], revision=scorer["revision"])
            return WhisperModel(folder, device="cpu", compute_type="int8")

        self.whisper = {code: whisper(SCORERS[f"words, {code}"]) for code in languages}
        self.speaker = session(SCORERS["speaker"])
        self.naturalness = session(SCORERS["naturalness"])

    def words(self, samples: np.ndarray, language: str) -> str:
        # One fixed decoding, as the usual retries at a higher temperature are random.
        segments, _ = self.whisper[language].transcribe(
            samples, language=language, beam_size=5, temperature=0.0, condition_on_previous_text=False
        )
        return " ".join(s.text.strip() for s in segments)

    def voice(self, samples: np.ndarray) -> np.ndarray:
        """A unit vector for who is speaking. The features are the ones the model was trained on."""
        import kaldi_native_fbank as knf

        options = knf.FbankOptions()
        options.frame_opts.dither = 0
        options.frame_opts.window_type = "hamming"
        options.mel_opts.num_bins = 80
        options.energy_floor = 0
        fbank = knf.OnlineFbank(options)
        fbank.accept_waveform(SCORING_RATE, (samples * 32768).tolist())
        features = np.stack([fbank.get_frame(i) for i in range(fbank.num_frames_ready)])
        features = (features - features.mean(axis=0)).astype("float32")
        vector = self.speaker.run(None, {"feats": features[None]})[0][0]
        return vector / np.linalg.norm(vector)

    def opinion(self, samples: np.ndarray) -> float:
        return float(self.naturalness.run(None, {"wave": samples[None]})[0][0])

    def score(self, path: Path, text: str, language: str) -> dict:
        """Words and naturalness, with the voice vector under "voice" for the caller to compare."""
        samples = load(path)
        seconds = len(samples) / SCORING_RATE
        # Too short for any scorer: nothing was said.
        silent = seconds < 0.3 or float(np.abs(samples).max()) < 1e-3
        heard = "" if silent else self.words(samples, language)
        wanted, got = normalise(text, language), normalise(heard, language)
        words, letters = align(wanted.split(), got.split()), align(list(wanted), list(got))
        return {
            "speech_seconds": 0.0 if silent else round(seconds, 2),
            "heard": heard,
            "word_errors": words["errors"], "word_total": words["total"],
            "char_errors": letters["errors"], "char_total": letters["total"],
            "missing_end": words["missing_end"], "extra_end": words["extra_end"],
            "mos": None if silent else round(self.opinion(samples), 3),
            "voice": None if silent else self.voice(samples),
        }


def score_real(scorers: Scorers, speakers: list[dict]) -> tuple[list[dict], dict]:
    """The held-out recordings, scored like the clones: the best any model could be expected to do."""
    rows, voices = [], {}
    for speaker in speakers:
        for clip in speaker["held_out"]:
            row = scorers.score(wav_path(clip), clip["text"], speaker["language"])
            voices.setdefault(speaker["name"], []).append(row.pop("voice"))
            rows.append({"id": clip["id"], "speaker": speaker["name"], "language": speaker["language"],
                         "gender": speaker["gender"], "text": clip["text"], **row})
            print(f"real {speaker['name']}: {row['heard']}", flush=True)
    for index, row in enumerate(rows):
        mine = voices[row["speaker"]]
        own = mine[index % len(mine)]
        others = [np.mean([own @ v for v in voices[s["name"]]]) for s in speakers
                  if s["language"] == row["language"] and s["name"] != row["speaker"]]
        row["similarity"] = round(float(np.mean([own @ v for v in mine if v is not own])), 4)
        row["other_speakers"] = round(float(np.mean(others)), 4)
        row["closest_other"] = round(float(max(others)), 4)
    return rows, voices


def read_run(run: Path, speakers: list[dict]) -> dict:
    """A run's speak.json, with what the plan already knows filled in.

    A runtime other than the engine can write that file too; docs/voice-bench.md lists its fields.
    """
    report = json.loads((run / "speak.json").read_text())
    people = {s["name"]: s for s in speakers}
    spoken = set()
    for clip in report["clips"]:
        speaker = people[clip["speaker"]]
        file = clip_file(clip)
        # In the order they were made: the first clip, and the first of each voice, cost more.
        state = "cold" if not spoken else "warm" if clip["speaker"] in spoken else "new voice"
        spoken.add(clip["speaker"])
        clip |= {"language": speaker["language"], "gender": speaker["gender"], "file": file, "state": state,
                 "text": SENTENCES[speaker["language"]][clip["text_id"]]}
        if not clip.get("error"):
            clip["audio_seconds"] = round(sf.info(run / file).duration, 2)
    languages = [code for code in SENTENCES if any(c["language"] == code for c in report["clips"])]
    cast = [s for s in speakers if s["language"] in languages]
    return {"method": method(), "languages": languages, "planned": planned(cast)} | report


def score(runs: list[Path]) -> list[Path]:
    plan = manifest()
    spoken = {run: read_run(run, plan["speakers"]) for run in runs}
    languages = {code for report in spoken.values() for code in report["languages"]}
    scorers = Scorers(sorted(languages))
    # Once for all runs: the real recordings do not change.
    real, voices = score_real(scorers, [s for s in plan["speakers"] if s["language"] in languages])
    RESULTS.mkdir(exist_ok=True)
    paths = []
    for run, report in spoken.items():
        for clip in report["clips"]:
            if clip.get("error"):
                wanted = normalise(clip["text"], clip["language"])
                # Nothing where words were wanted: all of them are missing.
                clip |= {"word_errors": len(wanted.split()), "word_total": len(wanted.split()),
                         "char_errors": len(wanted), "char_total": len(wanted)}
                continue
            clip |= scorers.score(run / clip["file"], clip["text"], clip["language"])
            voice = clip.pop("voice")
            clip["similarity"] = (
                None if voice is None else round(float(np.mean([voice @ v for v in voices[clip["speaker"]]])), 4)
            )
            print(f"{clip['file']}: {clip['heard']}", flush=True)
        used = {s["dataset"] for s in plan["speakers"] if s["language"] in report["languages"]}
        result = {
            **report,
            "scorers": SCORERS | {"versions": {p: version(p) for p in ("faster-whisper", "ctranslate2", "onnxruntime")}},
            "datasets": {name: plan["datasets"][name] for name in plan["datasets"] if name in used},
            "real": [row for row in real if row["language"] in report["languages"]],
        }
        path = RESULTS / f"{run.name}.json"
        path.write_text(json.dumps(result, ensure_ascii=False, indent=1) + "\n")
        paths.append(path)
    return paths

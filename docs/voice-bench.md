# Voice model benchmark

`bench/` measures voice-cloning models the same way each time: the same speakers, the same sentences, and the engine's own code (`Library.reference`, then `Engine.speak`). Results are kept in `bench/results/`, one JSON file for each run, and [voice-models.md](voice-models.md) is the table made from them.

## Run it on your Mac

```bash
uv run --project bench bench/run.py voxcpm2-8bit   # speaks, scores, writes bench/results/<run>.json
uv run --project bench bench/report.py             # writes docs/voice-models.md
```

This is the only way to get real speed numbers. Close other apps first. It downloads the model (if Vocula has not), about 0.3 GB of speech and 5 GB of scorers. The clips stay in `bench/runs/`, so you can listen to them. Commit the JSON and the table, never the audio.

Add `+no-transcript` to a model id to clone from the sound alone, which is what the engine does when a take has no words or a style is set.

## Run it on GitHub

Once the workflow is on `main`:

```bash
gh workflow run voice-bench.yml -f models='["voxcpm2-4bit", "zonos3-mini"]'
gh run download <run id> -n results -D bench/results
uv run --project bench bench/report.py
```

It uses one macOS runner at a time. Start the next batch when this one is done: GitHub keeps only one waiting run and cancels the one before it. The clips can be downloaded for three days by anyone signed in to GitHub.

## Add a model

One line: a `Spec` in [`bench/candidates.py`](../bench/candidates.py), or in the engine's `models.py` if the app should offer it. The engine's pinned mlx-audio has to support it.

A model that runs on something else can still be scored. `bench/run.py --export jobs` writes each speaker's reference clip and `jobs.json`, the sentences to speak. Put the audio in a folder under the `file` names given there, with a `speak.json`:

```json
{
  "model": "some-model", "label": "Some Model", "repo": "owner/name", "licence": "mit", "date": "2027-01-02",
  "runtime": "llama.cpp b1234", "machine": {"chip": "Apple A18", "memory_gb": 8},
  "download_gb": 0.1, "load_seconds": 0.5, "peak_process_gb": 0.4,
  "clips": [{"speaker": "en-f1", "text_id": "plain", "seed": 1, "compute_seconds": 1.2, "first_audio_seconds": 0.3}]
}
```

List the clips in the order they were made, as the first ones cost more. The times, `load_seconds` and `peak_process_gb` may be left out; a clip that could not be made gets `"error": "why"` instead of times. Then run `bench/run.py --score <folder>`.

## What is measured

| Number | How |
|---|---|
| Word and character errors | The clip is transcribed on the CPU, apart from the engine's own copy of Whisper: by Whisper large v3 turbo for English, and by PhoWhisper large for Vietnamese. Case, punctuation, digits or words for a number, and Vietnamese tone placement do not count. |
| Similarity | Cosine of WeSpeaker ResNet34-LM vectors between the clip and each of six real recordings of the speaker that the model never heard, averaged. Real recordings are scored against each other the same way, and against other people. |
| Naturalness | UTMOS22 strong, a model that predicts a listener's score from 1 to 5. |
| Failures | *Empty*; *cut off* (two or more words missing at the end, or far too short); *runaway* (three or more words too many at the end, or over 2.5 times the expected length); *error*. |
| First audio | From the request to the first sentence handed to the app. |
| Compute | Seconds of work for one second of speech. The first sentence of a voice also encodes its reference, so it is counted apart. |
| Memory | MLX's own peak, and the peak of the whole process as Activity Monitor counts it. Loading is included. |

Six speakers for each language, three women and three men. Each says four sentences (plain, a question, numbers, a long one) with two seeds: 48 clips for each language. English comes from LibriTTS dev-clean, where the held-out recordings are from another chapter than the reference. Vietnamese comes from Common Voice 22. `bench/pick.py` holds the rule that chose the speakers, and `bench/manifest.json` the clips and their checksums.

## What the numbers cannot tell

- **Speed on a GitHub runner is not your speed.** It is a virtual machine with 3 cores, 7 GB of memory and a shared GPU, and a large model may swap. Errors, similarity, naturalness and size carry over. Memory mostly does, but a full machine can make the process peak look smaller than it would be.
- **Small differences are ties.** The table says, for each pair of models, how large a true difference this test would find 8 times out of 10. With six speakers that is rarely small.
- **Vietnamese is measured less well.** On the real recordings the transcriber gets 3% of the words wrong in English and 10% in Vietnamese (16% with Whisper turbo, which is why PhoWhisper is used): Common Voice is recorded on people's own microphones, with accents, and some clips are only three seconds. PhoWhisper was trained on other parts of Common Voice, which may flatter the recordings. Compare a model with the other models, not with zero. A clone can have fewer errors than the recordings, as its sentences are easier.
- **Naturalness was learned from English and Chinese judges' scores**, and it also marks down noisy recordings. Use it to compare models in one language, not as a grade, and not between languages.
- **Similarity is not a listener.** It follows timbre, and partly the microphone. It does not hear a wrong rhythm or accent. Listen before you choose.
- Vietnamese numbers are written as words, because some models read digits only in English. How a model reads Vietnamese digits is not tested.
- The speakers are public, so a model may have been trained on them.
- Not tested: styles, other languages, scripts of several minutes, and phone recordings.

## Speech and licences

Only the ids, checksums and words of the recordings are in this repository. [LibriTTS](https://www.openslr.org/60/) is CC BY 4.0 (Zen et al., 2019). [Common Voice](https://commonvoice.mozilla.org/) is CC0; its users promise not to try to identify the speakers. Do not use the cloned voices for anything but this test.

## Small models for the phone (Pocket TTS, Chatterbox Nano)

`bench/phone/` makes the clips of two Core ML models on a Mac runner; the same scorers then judge them (`.github/workflows/phone-bench.yml`). This is written before the first run.

**The decision.** Build a small model into Vocula only if, in English, all of these hold:

1. Word errors are at most the real recordings' plus 2 points (3% for English, so 5%).
2. At most 2 of 48 clips fail (*empty*, *cut off*, *runaway*, *error*). A clip that was skipped or could not be made counts as a failure, never as a fast or good one.
3. Similarity is within the difference this test can see (the report's "detectable difference") of `voxcpm2-8bit`, the report's baseline. A larger gap is reported as a worse clone, and the owner decides whether the size is worth it. A gap below it is a tie.
4. A person listens to six clips and agrees the voice is the speaker's. Scores do not replace this.

Speed is not part of the decision: a virtual Mac has no Neural Engine, so its seconds say nothing about an iPhone. Memory of the process is read, but an iPhone figure needs a phone.

**The noise.** 6 speakers, 4 sentences, 2 seeds, one run of each clip. The scorers' seed noise and detectable difference (from `bench/scoring.py`) are printed in the report; an effect smaller than them is not reported as an effect. Pocket TTS cannot be given a seed through FluidAudio's public calls, so its two "seeds" are two unseeded draws. Every number is kept with its run count, in `speak.json` (`runs_per_clip`, `seeds`).

**What else a number could measure.** A failed clip leaves `"error"` in `speak.json` and no time; it is scored as all words missing. An empty or almost silent clip (under 0.3 s) is an error too. Chatterbox must have its watermark loaded, or the run stops: the watermark changes the audio that is scored.

**Compute units.** Core ML does not report where an operation ran. `compute_units` in `speak.json` is what the packages' source asks for, not a measurement.

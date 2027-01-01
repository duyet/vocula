# Vong

Clone your own voice on your Mac, then use it to narrate videos. *Vọng* is Vietnamese for echo.

Read a line while holding the microphone. Vong keeps your cleanest takes as the reference, and [VoxCPM2](https://github.com/OpenBMB/VoxCPM) speaks new text in that voice. Claude Code can use the same voice through MCP.

![Speak screen](docs/speak.png)

## Requirements

- Apple Silicon Mac, 16 GB of memory, macOS 14 or later
- Command line tools (`xcode-select --install`). Xcode is not needed.
- [uv](https://docs.astral.sh/uv/)
- About 5 GB of disk for the default model and Python packages

## Install

```bash
cd engine && uv sync
cd ../app && ./build.sh --install
cd ..
```

The first generation downloads the model (3.2 GB). The app remembers where this checkout's `engine` folder is, so rebuild if you move it.

## Use

1. **New voice**, then confirm it is your voice or that the speaker agreed.
2. **Teach.** Hold the microphone, or ⌃⌥R from any app, and read the line in English or Vietnamese. Words light up as they are heard, where macOS supports on-device recognition for that language.
3. **Speak.** Type a script and press Return. Each sentence plays as soon as it is ready.

![Teach screen](docs/teach.png)

## Claude Code

```bash
claude mcp add --scope user vong -- "$PWD/engine/.venv/bin/vong-mcp"
```

| Tool | What it does |
|---|---|
| `list_voices` | Voices and whether each is ready |
| `list_models` | Available models |
| `speak` | One WAV, with per-sentence timings |
| `narrate` | One WAV per scene line, plus `manifest.json` with start times and durations |

Then ask, for example: *"Narrate these five scenes in my voice into /path/to/video/audio, then time the captions from the manifest."*

## How "learning" works

Vong does not train model weights. Each take is scored for level, clipping, noise and length, and rejected if it has a problem. The best takes in the language of your text are joined into a reference of about 12 seconds. More takes give it better ones to choose from.

## Models

| Id | Download | Status |
|---|---|---|
| `voxcpm2-8bit` | 3.2 GB | Default, tested in English and Vietnamese |
| `voxcpm2-4bit` | 2.3 GB | Untested |
| `voxcpm2-bf16` | 5.0 GB | Untested |
| `qwen3-tts` | 2.4 GB | Untested, no Vietnamese |
| `chatterbox` | 2.6 GB | Untested, English |

To add a model, add a `Spec` to [`engine/src/vong/models.py`](engine/src/vong/models.py). Any [mlx-audio](https://github.com/Blaizzy/mlx-audio) model that clones from reference audio fits.

## Speed

On an M2 with 16 GB, the 8-bit model takes about 1.5 to 2 seconds to make 1 second of speech once loaded. The first sentence starts after 3 to 5 seconds, and long scripts may pause between sentences while playing live.

## Privacy

Recordings, voices and generated audio stay in `~/Library/Application Support/Vong`. Speech recognition for the live words runs on-device. The network is used only to download packages and models.

The app and MCP server share one local service on `127.0.0.1:47821`, so only one copy of the model is in memory. It needs a token from an owner-only file and refuses browser requests. The model unloads after 10 idle minutes.

## Responsible use

Clone only your own voice, or one whose owner has agreed. Say so when audio is generated. Do not use it to impersonate anyone.

## Development

```bash
(cd engine && uv run python -m unittest discover -s tests)
./app/build.sh
```

MIT license. Model weights have their own licenses; VoxCPM2 is Apache-2.0.

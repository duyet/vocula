# Vocula

[![CI](https://github.com/duyet/vocula/actions/workflows/ci.yml/badge.svg)](https://github.com/duyet/vocula/actions/workflows/ci.yml) [![Release](https://img.shields.io/github/v/release/duyet/vocula)](https://github.com/duyet/vocula/releases/latest)

Clone your voice locally. Vocula clones your voice on your own Mac, so Claude Code can narrate videos in it, and your recordings stay on your devices. Vocula is Latin for a small voice.

Read a short text aloud. Vocula keeps your cleanest takes as the reference, and [VoxCPM2](https://github.com/OpenBMB/VoxCPM) speaks new text in that voice. Claude Code can use the same voice through MCP.

![Speak screen](docs/speak.png)

## Requirements

- Apple Silicon Mac, 16 GB of memory, macOS 14 or later
- Command line tools (`xcode-select --install`). Xcode is not needed.
- [uv](https://docs.astral.sh/uv/)
- About 5 GB of disk for the default model and Python packages, plus 1.6 GB if you add the speech model

## Install a release

You need [uv](https://docs.astral.sh/uv/) for the engine:

```bash
uv tool install --python 3.12 "git+https://github.com/duyet/vocula#subdirectory=engine"
```

That installs the latest code. To match a release, add its tag after the repository address, as in `vocula@v0.1.5#subdirectory=engine`.

Then download `Vocula-<version>-macos-arm64.zip` from [Releases](https://github.com/duyet/vocula/releases/latest), unzip it and move `Vocula.app` to Applications. The app is not notarized by Apple, so macOS blocks the first start: open *System Settings, Privacy & Security* and choose **Open Anyway**.

## Build from source

```bash
cd engine && uv sync
cd ../app && ./build.sh --install
cd ..
```

The first clip downloads the model (3.2 GB), or get it under **Models** before. The app remembers where this checkout's `engine` folder is, so rebuild if you move it.

## Use

1. Confirm it is your voice, or that the speaker agreed. The **+** beside **Voices** adds another voice.
2. **Recordings.** Press **Record audio** and read the text, or drop files. Holding ⌃⌥R records from any app.
3. **Speak.** Type a script, or press the microphone and say it, and press Return. Each sentence plays as soon as it is ready.

## Languages

The drop-down lists what the selected model can speak: 30 languages for VoxCPM2. **Auto** works it out from your speech or text, and you can always pick another.

English, Vietnamese, Chinese, Japanese, Korean, French, German, Spanish, Portuguese and Italian have texts to read. In any other language, say anything for a few seconds, correct the words, and save the take.

Words appear while you speak, using Apple's on-device recognition where this device has it. For the other languages, and for **Auto**, the Mac can use a speech model, [Whisper large v3 turbo](https://huggingface.co/mlx-community/whisper-large-v3-turbo-asr-fp16) (1.6 GB). It downloads only when you press the button. An iPhone shows those words when you are done, not while you speak.

![Adding audio to a voice on a Mac](docs/teach.png)

## iPhone

<img src="docs/iphone-speak.png" width="260" alt="Speaking on an iPhone, with the word being said lit up"> <img src="docs/iphone-record.png" width="260" alt="A voice's recordings on an iPhone"> <img src="docs/iphone-clips.png" width="260" alt="Voices and earlier clips on an iPhone">

The app works without a Mac. It speaks what you type with the device's built-in voice, in every language that has one, and keeps the lines you record on the device. Its one screen is for speaking: words light up as they are said, and the voice above them moves along. Your voices are in the row at the top, beside Settings. Every clip stays in the list below until you delete it.

A Mac is optional. **Settings, Advanced, Use a Mac** pairs one:

| | Without a Mac | With a Mac |
|---|---|---|
| Voice you hear | Built into the device | Your own, copied from your recordings |
| Effects and export | Yes | Yes |
| Record lines, add audio files | Kept on the device, not checked | Checked, and the best are used |
| Words of your recordings, dictation | Languages Apple recognises on the device | All of them, with the speech model |
| Style directions | No | Yes |
| Network | One request a day, in the App Store copy only: Apple is asked whether a newer Vocula is out. Nothing else | The same request, and the same network as the Mac, which must be awake |

After pairing, the app offers to move your recordings to the Mac. When the Mac is asleep or away, the app goes back to working on its own, and it uses the Mac again once it can reach it. A switch on the same page turns the Mac off without unpairing.

Finished clips can play as **Chipmunk**, **Deep**, **Cave** or **Radio**, and leave through the share sheet as M4A or WAV, whichever **Settings** says. The shuffle button fills the box with a random line.

In the app from the App Store, five new clips a day are free. A purchase lifts that limit, for life or by the week. Playing, effects, sharing and recording stay free, and so does everything on the Mac. The limit starts only when the App Store offers the purchases, so a copy you build yourself has none.

The model that copies a voice does not run on the iPhone: it needs more memory and time than a phone can reasonably give.

You need Xcode and [XcodeGen](https://github.com/yonaskolb/XcodeGen) (`brew install xcodegen`):

```bash
cd app && xcodegen generate && open Vocula.xcodeproj
```

The app runs on iPhone and iPad. To send it or a sandboxed Mac build to testers, see [TestFlight](docs/testflight.md). Before an App Store submission, see [docs/app-store.md](docs/app-store.md) and [PRIVACY.md](PRIVACY.md).

Releases also carry an unsigned `.ipa`, for people who sign apps with their own tools.

In Xcode, pick your team under *Signing & Capabilities*, choose your iPhone and run. With a free Apple ID the app stops opening after 7 days until you run it again.

To pair, in the Mac app open **Settings**, turn on **iPhone access**, and scan the code in the app or with the iPhone Camera. Confirm the Mac's name, and allow Local Network when iOS asks.

## Claude Code

From a release install:

```bash
claude mcp add --scope user vocula -- ~/.local/bin/vocula-mcp
```

From a source checkout, run this in the repository root:

```bash
claude mcp add --scope user vocula -- "$PWD/engine/.venv/bin/vocula-mcp"
```

| Tool | What it does |
|---|---|
| `list_voices` | Voices and whether each is ready |
| `list_models` | The models, and which of them are on the Mac |
| `speak` | One WAV, with per-sentence timings |
| `narrate` | One WAV per scene line, plus `manifest.json` with start times and durations |

Then ask, for example: *"Narrate these five scenes in my voice into /path/to/video/audio, then time the captions from the manifest."*

## How "learning" works

Vocula does not train model weights. Each take is checked for level, clipping, noise and length, and rejected if it has a problem. The best takes in the language of your text are joined into a reference of about 12 seconds. More takes give it better ones to choose from. **Recordings** shows which ones are used. Vocula does not notice echo, music or another person, so listen once yourself.

## Models

**Models** in the Mac app lists them, with what each is good for, its languages, its licence and what was measured. Get, update and remove models there, and hear one in your voice before you choose it. **Clean up** shows what every download takes and what nobody needs.

| Id | Download | Status |
|---|---|---|
| `voxcpm2-8bit` | 3.2 GB | Default, tried in English, Vietnamese and French |
| `voxcpm2-4bit` | 2.3 GB | Untested |
| `voxcpm2-bf16` | 5.0 GB | Untested |
| `qwen3-tts` | 2.5 GB | Untested, ten languages |
| `chatterbox` | 3.2 GB | Untested, English |

**Compare in my voice** lets up to four models on the Mac say one sentence, next to a real recording of you. You hear them without their names, in a random order and equally loud, pick the one that sounds most like you, and can then make it the model of your voice.

Each voice keeps the model you choose for it, after a restart too. A paired iPhone and Claude Code use the same one, and the iPhone can choose another that is on the Mac, under **Settings**, **Voice models** (on an iPad, **Models**). Claude Code can name another for one request. Neither can start a download: a model has to be got on the Mac first. If a voice's model is not available any more, the default speaks and Vocula says so.

[`registry/v1.json`](registry/v1.json) lists the models, and the exact files of each with their size and SHA-256. Only those files are downloaded, and a file that is different is refused. They are kept in `~/Library/Application Support/Vocula/models`. A model that an older Vocula downloaded is checked and used again without another download.

To add a model, see [The model registry](CONTRIBUTING.md#the-model-registry). Any [mlx-audio](https://github.com/Blaizzy/mlx-audio) model that clones from reference audio fits.

## Speed

On an M2 with 16 GB, the 8-bit model takes about 1.5 to 2 seconds to make 1 second of speech once loaded. The first sentence starts after 3 to 5 seconds, and long scripts may pause between sentences while playing live.

## Privacy

Recordings, voices and generated audio stay in `~/Library/Application Support/Vocula`. Speech recognition runs on the device with Apple's recognizer, or on your Mac with the speech model; an iPhone sends that audio to your paired Mac. The network is used only to download packages and models, and to ask GitHub for the newest list of models: once a day, when you open **Models**, and again every hour while a request fails. That request says nothing about you, your voices or this Mac, but GitHub sees its IP address. The same list names the newest Vocula, so the Mac app learns of a newer version without a request of its own. The iPhone and iPad app from the App Store asks Apple's public lookup, `itunes.apple.com/lookup?bundleId=net.duyet.vocula`, once a day for the newest version, and shows a line with a button to the App Store when there is one. A copy from TestFlight, or one you built yourself, does not ask that. Every copy asks Apple's App Store, through StoreKit, which purchases exist and which you own, when the app starts and when it comes to the front; that lifts the daily limit on new clips. See [PRIVACY.md](PRIVACY.md).

The app and MCP server share one local service on `127.0.0.1:47821`, so only one copy of the model is in memory. It needs a token from an owner-only file and refuses browser requests. The model unloads after 10 idle minutes.

**iPhone access** is off until you turn it on. It adds an encrypted port (47822) on your network, with a separate token and a certificate the phone pins from the pairing code. A phone cannot change this setting, choose where files are written, or read anything but Vocula's recordings. Anyone who has the pairing code can use your voices until you turn access off, which closes the port, cuts open connections and discards the token. It stays on across restarts of the service until you turn it off.

## Responsible use

Clone only your own voice, or one whose owner has agreed. Say so when audio is generated. Do not use it to impersonate anyone.

## Development

```bash
(cd engine && uv run python -m unittest discover -s tests)
./app/build.sh       # Mac app
./app/build-ios.sh   # unsigned iPhone app, needs Xcode
(cd app && swift test)        # app tests, needs Xcode
./app/screenshots.sh # simulator screenshots in four sizes, needs Xcode
```

To release, push a tag such as `v0.1.5`; GitHub Actions tests, builds and publishes it.

MIT license. Model weights have their own licenses; VoxCPM2 is Apache-2.0.

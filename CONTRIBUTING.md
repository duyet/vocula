# Contributing

## Build and check

You need an Apple Silicon Mac with macOS 14 or later, the command line tools and [uv](https://docs.astral.sh/uv/). The iPhone app also needs Xcode; `build-ios.sh` installs XcodeGen with Homebrew if it is missing.

```bash
(cd engine && uv sync --locked && uv run python -m unittest discover -s tests)
./app/build.sh            # Mac app, in app/build; --install copies it to /Applications
./app/build-ios.sh        # unsigned iPhone app, needs Xcode
```

CI (`.github/workflows/ci.yml`) runs these on `xcode-27` for pull requests and for pushes to `main`, except changes to documents only. [docs/ci.md](docs/ci.md) has the notes on speed and caching.

## Layout

| Path | What is there |
|---|---|
| `engine/src/vocula/` | Python engine: `service.py` (HTTP service), `models.py` (speech models), `registry.py` (which models there are), `downloads.py` (their files), `shelf.py` (getting and removing them, and what the Models page shows), `voices.py` and `audio.py` (takes and audio), `share.py` (iPhone access), `paths.py` (data folder and token) |
| `engine/src/vocula/mcp_server.py`, `client.py` | MCP server for Claude Code, and the client it uses to reach the service |
| `engine/tests/` | Engine tests |
| `registry/` | The list of models that every Mac reads, its schema and its check |
| `app/Sources/Shared/` | Screens, app model and engine client used by both apps |
| `app/Sources/Mac/` | Mac-only code, built with `app/Package.swift`, and from `app/project.yml` for TestFlight |
| `app/Sources/iOS/` | iPhone-only code, built from `app/project.yml` |

## Standards

All platforms (Mac, iPhone and iPad) share the bundle id `net.duyet.vocula`.

**Engine**

- One service process holds the models. The Mac app and the MCP server both talk to it.
- All model work runs on one worker thread. MLX streams belong to a thread, and two generations would not fit in memory.
- `POST /compare` says one text with two to four models, one after another, as one job. Its clips are deleted after an hour. Before the person has picked, the app shows nothing that tells a model apart: the page takes its words only from `Round` in `Compare.swift`, and a test reads them all.
- The service listens on `127.0.0.1:47821`. Every request needs the token from an owner-only file. Requests with an `Origin` header or an unexpected `Host` are refused.

**iPhone access**

- It is a second TLS listener (port 47822) that exists only while the owner turns it on, with its own token.
- The phone accepts only the certificate whose fingerprint is in the pairing link, and only a `.local` host name.
- A phone cannot choose where files are written, change sharing, get, stop or remove a model, give a voice a model that is not on the Mac, or stop the Mac's own work. It can fetch only WAV files that Vocula stores.

**Model downloads**

- A download starts only when a person asks for it in the Mac app: **Get** or **Update** under **Models**, the button for the speech-to-text model, or a clip for a voice whose model is not here yet. The app shows that download and can stop it.
- In the engine, only `POST /models/{id}` and `POST /stt` start one, and a phone may use neither. `POST /speak` and `POST /compare` never do: a phone or an MCP client that asks for a model the Mac lacks is told to get it there. Nobody may be at the Mac to see several gigabytes arrive.
- Do not add a download that no user action asked for. The one exception is the list of models: once a day, and when a person opens **Models** if the list is older than an hour.
- Never delete a file that Vocula did not fetch, and count as free only what the disk gives back. A file can be a hard link that another program has too.
- A newer version of a model replaces nothing by itself. The older one stays in use until the person presses **Update**.
- Model libraries run offline. They find files by name in Vocula's own folder, where each was checked.

### The model registry

`registry/v1.json` lists the models. Every Mac asks for the copy on `main` at least once a day while Vocula runs, so a merge reaches people without a release. It can only describe: the code that runs a model (`ADAPTERS` and `DEFAULT_MODEL` in `models.py`) and the owners whose files may be fetched (`OWNERS` in `downloads.py`) stay in the engine.

To change it:

1. Take the commit, sizes and SHA-256 from Hugging Face's own answer, `https://huggingface.co/api/models/<owner>/<name>?blobs=true`. It gives the SHA-256 of large files; download small ones at that commit and compute it. Read what you add: a hash proves which file it is, not that it is good.
2. List only files the model needs. Data only: no Python and no pickle. The files of a commit that is already listed never change: a Mac that has them would count the model as missing. Use a newer commit.
3. Put a number under `measured` only if Vocula measured it, with method, device and date. What others say goes to `reported`, with who said it.
4. Raise `serial` and set `updated`. Apps refuse a lower serial.
5. Keep every entry. A model that is no longer offered gets `"status": "withdrawn"` and a reason, so that people who have it can read why and remove it.
6. Copy both files to the engine, and run the check, as CI does:

```bash
cp registry/v1.json engine/src/vocula/registry.json
cp registry/v1.schema.json engine/src/vocula/registry.schema.json
uv run --project engine python registry/check.py
```

`needs_vocula` says which version first has the code for a build; older ones leave the build out. The default model and the speech-to-text model have to keep working in every version that reads `v1.json`, or those versions refuse the whole file. A change that cannot do that needs a `v2.json`.

**App**

- Keep SwiftUI state in the `@Observable` model (`AppModel`), not in `@State`. The Mac app is built with the command line tools only, and that macro needs Xcode.

**Repository**

- Pin every third-party GitHub Action to a commit SHA.
- Use semantic commit messages in simple English, for example `fix(ios): show the language drop-down with an arrow`.
- Add or update an engine test when engine behavior changes.

## Release

Push a `v*` tag, for example `v0.2.0`. `.github/workflows/release.yml` runs CI, then publishes a GitHub release with the Mac app, the unsigned `.ipa`, the engine packages and `SHA256SUMS`.

See [docs/STATUS.md](docs/STATUS.md) for what is done and what is not yet checked.

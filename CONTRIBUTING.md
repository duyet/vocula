# Contributing

## Build and check

You need an Apple Silicon Mac with macOS 14 or later, the command line tools and [uv](https://docs.astral.sh/uv/). The iPhone app also needs Xcode; `build-ios.sh` installs XcodeGen with Homebrew if it is missing.

```bash
(cd engine && uv sync --locked && uv run python -m unittest discover -s tests)
./app/build.sh            # Mac app, in app/build; --install copies it to /Applications
./app/build-ios.sh        # unsigned iPhone app, needs Xcode
```

CI (`.github/workflows/ci.yml`) runs these on `macos-26` for pull requests and for pushes to `main`, except changes to documents only. [docs/ci.md](docs/ci.md) has the notes on speed and caching.

## Layout

| Path | What is there |
|---|---|
| `engine/src/vocula/` | Python engine: `service.py` (HTTP service), `models.py` (speech models), `voices.py` and `audio.py` (takes and audio), `share.py` (iPhone access), `paths.py` (data folder and token) |
| `engine/src/vocula/mcp_server.py`, `client.py` | MCP server for Claude Code, and the client it uses to reach the service |
| `engine/tests/` | Engine tests |
| `bench/` | Benchmark of the speech models; see [docs/voice-bench.md](docs/voice-bench.md) |
| `app/Sources/Shared/` | Screens, app model and engine client used by both apps |
| `app/Sources/Mac/` | Mac-only code, built with `app/Package.swift`, and from `app/project.yml` for TestFlight |
| `app/Sources/iOS/` | iPhone-only code, built from `app/project.yml` |

## Standards

All platforms (Mac, iPhone and iPad) share the bundle id `net.duyet.vocula`.

**Engine**

- One service process holds the models. The Mac app and the MCP server both talk to it.
- All model work runs on one worker thread. MLX streams belong to a thread, and two generations would not fit in memory.
- The service listens on `127.0.0.1:47821`. Every request needs the token from an owner-only file. Requests with an `Origin` header or an unexpected `Host` are refused.

**iPhone access**

- It is a second TLS listener (port 47822) that exists only while the owner turns it on, with its own token.
- The phone accepts only the certificate whose fingerprint is in the pairing link, and only a `.local` host name.
- A phone cannot choose where files are written, change sharing, or stop the Mac's own work. It can fetch only WAV files that Vocula stores.

**Model downloads**

- The speech-to-text model downloads only when a person presses the button on the Mac. A phone cannot start that download.
- A voice model downloads the first time speech is requested with it. This includes a request from a paired phone or an MCP client that names a model the Mac does not have yet.
- Do not add a download that no user action asked for.

**App**

- Keep SwiftUI state in the `@Observable` model (`AppModel`), not in `@State`. The Mac app is built with the command line tools only, and that macro needs Xcode.

**Repository**

- Pin every third-party GitHub Action to a commit SHA.
- Use semantic commit messages in simple English, for example `fix(ios): show the language drop-down with an arrow`.
- Add or update an engine test when engine behavior changes.

## Release

Push a `v*` tag, for example `v0.2.0`. `.github/workflows/release.yml` runs CI, then publishes a GitHub release with the Mac app, the unsigned `.ipa`, the engine packages and `SHA256SUMS`.

See [docs/STATUS.md](docs/STATUS.md) for what is done and what is not yet checked.

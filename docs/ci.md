# CI notes

Lessons for a Swift app (XcodeGen, simulator tests) with a Python engine (uv) on GitHub-hosted macOS runners. Times are from this repository on `macos-26`, where it ran until 0.1.4; measure your own before you copy a fix.

## Runners are the limit, not minutes

- Standard runners are free for public repositories, but a Free or Pro account runs only 5 macOS jobs at a time, across all its repositories. Jobs here waited from 5 minutes to nearly two hours to start, far longer than most of them ran.
- GitHub has two pools of Macs: `macos-26`, which stops at Xcode 26, and `xcode-27`. App Store Connect takes only iOS 27 SDK builds from April 2027, so everything that ships builds on `xcode-27`. Either pool can keep a job waiting for an hour while the account has free slots.
- Count macOS jobs per push. Join short jobs into one: each job queues, checks out and sets up on its own. Give each check step `if: ${{ !cancelled() }}` so one failure does not hide the others.
- This repository runs every check, the simulator tests included, in one job. Steps that share a machine can trip over each other, so stop the apps and servers a test leaves running before the next check.
- Split a job only when the parts need different permissions or secrets, or one must not block the other.
- Cancel superseded pull request runs with `concurrency`. A new run goes to the back of the queue, so push a batch of commits, not one at a time.
- `cancel-in-progress: false` still cancels the *waiting* run when a third one arrives. Do not rely on it to run every commit.
- Skip builds for documents with `paths-ignore`. If you make a check required, a skipped workflow leaves it pending, so decide that first.
- Give every macOS job `timeout-minutes`. A hung job holds one of the five slots for six hours.
- Put work that does not need Apple tools (lint, docs, decisions about what changed) on Linux.

## Look for waiting before you cache

The biggest delays were not compilation.

- Python's `HTTPServer` looks up the machine's name when it binds. On a macOS runner this took half a minute or more, and the engine tests took 500 s instead of 10 s. Override `server_bind` to skip it.
- A slow step that does almost nothing is a timeout somewhere. Read the log timestamps inside the step, not only the step time.
- A first simulator boot took 100 to 160 s. Starting it in the first step, and building while it boots, should hide most of that (not yet measured here). `xcrun simctl bootstatus <id> -b` waits later.
- Boot one simulator at a time on a 7 GB runner.
- After the boot, the first `xcodebuild test-without-building` still took 100 to 190 s to start the first test.
- Build once with `build-for-testing`, then test every device with `test-without-building`.
- A generic simulator destination builds for arm64 and x86_64. Pass `ARCHS=arm64` on Apple Silicon runners.

## Caches

| What | Cache it? | Why |
|---|---|---|
| uv downloads (`setup-uv`) | Default settings | Wheels download in about 4 s. The default keeps only what uv built itself, so the cache is small. |
| SwiftPM `.build`, DerivedData, with no package dependencies | No | A clean build takes about 50 s. A new checkout gives every source a new modification time, so restored build products are likely rebuilt, and a large cache takes time to move. |
| `SourcePackages` and `~/Library/Caches/org.swift.swiftpm`, with large dependencies | Worth measuring | This saves the downloads. Check the log for real reuse, not only a cache hit. |
| Homebrew tools | No | `brew install xcodegen` took 6 s. |
| Anything in a signing or release job | No | See below. |

- A repository has 10 GB of cache by default. Entries unused for 7 days are removed, then the least recently used.
- A run reads caches from its own branch, its base branch and the default branch. A pull request's cache belongs to its merge ref, and no other pull request can use it. So the cache that helps pull requests is the one written on `main`.
- A `restore-keys` fallback never removes stale files, and a DerivedData cache can keep products of old targets.

## Signing and release jobs

- Treat a cache as input that another run wrote. Restore none in a job that signs or publishes; turn off the ones that are on by default (`enable-cache: false`).
- Anyone who can open a pull request can read the base branch's caches. Never cache a secret.
- Keep signing secrets in an environment that only `main` can use. Never run pull request code with them (`pull_request_target`).
- Pin actions to a commit SHA.

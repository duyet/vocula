# Status

As of 2027-01-01.

## Releases and pull requests

| Item | State |
|---|---|
| 0.1.0 | Tagged `v0.1.0`. The release run has not finished, so there is no published release yet. |
| 0.1.1 | Open in [PR #3](https://github.com/duyet/vocula/pull/3): any model language, language drop-down, auto-detect and live speech-to-text. |
| Slow server start on CI | Fix open in [PR #2](https://github.com/duyet/vocula/pull/2). |
| Dependency updates | Renovate runs weekly and groups updates into one pull request. |

## Platforms

| Platform | State |
|---|---|
| Mac (Apple Silicon, macOS 14.4 or later) | Main app. Not notarized. |
| Mac, sandboxed for TestFlight | Needs the engine installed and started by hand; see [TestFlight](testflight.md#the-mac-app). Not uploaded yet. |
| iPhone (iOS 17 or later) | Client of a Mac on the same network. Releases are set up to carry an unsigned `.ipa`. Not run on a physical device. |
| iPad | In progress. |
| TestFlight workflow | In progress. |

## Checked by hand

On a Mac (M2, 16 GB):

- Speech generation in English, Vietnamese and French.
- Speech to text in French.
- The new Mac screens.
- The iPhone layout, run as a Mac Catalyst app.

## Not checked

- Microphone, live words and dictation in the running app.
- The global hot key.
- Choosing the data folder in the open panel of the sandboxed Mac app.
- Any physical iPhone or iPad.
- Practice lines in other languages, by a native speaker.
- Voice models other than the default `voxcpm2-8bit`.

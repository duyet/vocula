# Status

As of 2027-01-02.

## Releases

| Item | State |
|---|---|
| 0.1.0 | Released as `v0.1.0`. |
| 0.1.1 | Never tagged; only on TestFlight. Upload or record a voice, any model language, language drop-down and auto-detect, live speech-to-text. |
| 0.1.2 | Never tagged; 0.1.3 has all of it. The iPhone and iPad app works on its own by default, in a new design. Pairing with a Mac is a page in Settings. |
| 0.1.3 | The Mac app in the same design: voices in a sidebar, one page to speak, one page to add audio, and Settings. |
| 0.1.4 | Pairing no longer fails when a device is slow to judge the Mac's certificate. Texts and pictures for the App Store. |
| 0.1.5 | Compact pages on iPhone, iPad and Mac, clips that stay, one flowing text to read. Five free clips a day on iPhone and iPad, with a purchase that lifts the limit once the App Store offers it. See the [changelog](../CHANGELOG.md). |
| TestFlight | 0.1.4 build 4.1 for iPhone, iPad and Mac. A tester tried recording on an iPhone with build 3.1. Nothing submitted for App Review. |
| Dependency updates | Renovate runs weekly and groups updates into one pull request. |

## Platforms

| Platform | State |
|---|---|
| Mac (Apple Silicon, macOS 14 or later) | Main app. Not notarized. |
| Mac, sandboxed for TestFlight | Needs the engine installed and started by hand; see [TestFlight](testflight.md#the-mac-app). |
| iPhone and iPad (iOS 17 or later) | Works on its own with the built-in voice; pairs with a Mac for the person's own voice. Tested in the simulator, not on a physical device. |

## Checked by CI

- Engine tests, Swift unit tests, and the Mac app starting its engine.
- The list of models in `registry/`: its schema, its copy in the engine, and that the engine can run every build. The
  downloads are tested against a small local server, not Hugging Face.
- The iPhone and iPad app pairing with a real engine in the simulator, over loopback: the simulator on
  GitHub runners cannot look up the Mac's `.local` name.
- On an iPhone and an iPad alone: making a clip, effects, sharing, clips that stay, recording and deleting a voice with a
  stand-in microphone, every page of Settings, the daily limit, and both purchases in Xcode's test store.
- The sandboxed Mac app launching, and both archives.

## Checked by hand

On a Mac (M2, 16 GB):

- Speech generation in English, Vietnamese and French.
- Speech to text in French.

## Not checked

- Microphone, live words and dictation in the running app.
- Uploading real recordings.
- The global hot key.
- Choosing the data folder in the open panel of the sandboxed Mac app.
- Any physical iPhone or iPad, including the `.local` lookup when pairing.
- Practice lines in other languages, by a native speaker.
- Voice models other than the default `voxcpm2-8bit`.
- On a Mac since downloads are pinned to exact files: a full download, the reuse of a model that an older Vocula
  downloaded, and a clip with the network off. No app has read the list of models from GitHub yet.
- Choosing a model for one voice in the running apps.
- **Models** in the running Mac app: getting, stopping, updating and removing a real model, hearing one before it is
  chosen, and how much space macOS really gives back.
- **Compare** in the running Mac app: three real models one after another on a Mac with 16 GB, whether they come out
  equally loud to the ear, and the page with VoiceOver.
- **Models** and **Compare** on an iPhone or iPad with a real Mac: choosing a model there, hearing it, and a comparison
  over Wi-Fi. CI opens the page with a real engine that has no model, and takes pictures of the rest with made-up data.

## Open

- An MCP caller that names no language gets English reference takes for French and similar text.
- An older engine that is still running is reported, not restarted.
- The hot key panel does not highlight the words of a guided line.
- `pillow` has a moderate security alert with no fixed version yet.

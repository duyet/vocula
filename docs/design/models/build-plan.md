# Build plan

Each slice ships alone and is useful alone. "Device" is what a simulator or a test cannot show.

**Most for the least: slice 1.** Small, no new screen, and it fixes two faults that exist today. Compare (5) has nothing to save without it.
**Most wanted, most work: slice 10,** cloning on an iPhone alone.

| # | Slice | Files | Check | Device |
|---|---|---|---|---|
| **1** | **The voice keeps its model.** `model` in `voice.json`; `/speak` without a model uses it; the Mac picker saves it; fall back to the default if it is gone | `engine/src/vocula/voices.py`, `service.py`, `mcp_server.py`; `app/Sources/Shared/AppModel.swift`, `Engine.swift`; `app/Sources/Mac/SettingsView.swift` | Test: set a model, restart the service, speak without naming one, the saved one is used. Same through the phone's and the MCP path. Old `voice.json` still loads | Mac: quit and open. iPhone: a clip uses the Mac's choice |
| 2 | **Honest recordings.** Words instead of the score, four measures behind a tap, the strip, one next step | `service.py` (give the picked takes), `Engine.swift` (read `level_db`, `snr_db`, `clipped`), `Gauge.swift`, `app/Sources/Mac/RootView.swift`, `app/Sources/iOS/Voices.swift` | Test per word and per next step. The strip's list equals `pick_takes`. A take with no check never shows 0 | One noisy and one clean recording on each |
| 3 | **Pinned downloads.** `registry/v1.json` and its schema, a copy in the engine; listed files at a fixed commit, size and SHA-256 checked; no Python files; no token, no usage reports | `registry/`, `engine/src/vocula/models.py`, new `registry.py`, `engine/tests/test_engine.py`, CI step for the schema | Tests: wrong hash is refused and removed, a file not in the list is never asked for, a lower serial is refused, unknown fields pass. The model still loads with the network off | Mac: one real download of 3.2 GB, then a clip offline |
| 4 | **Models page on the Mac.** List, model page, get, stop, remove, clean up | `service.py` (`GET /models` with states, `POST` and `DELETE /models/{id}`, Mac only), new `app/Sources/Shared/Models.swift`, `RootView.swift`, `SettingsView.swift` (picker goes) | Tests: the phone gets 403 for get and remove; no space stops before the first byte; freed size equals the disk. A picture per state | Mac: stop in the middle, sleep, full disk |
| 5 | **Compare.** Blind, names, use it | `service.py` (one job, several models), new `app/Sources/Shared/Compare.swift`, `Audio.swift` (same loudness) | Tests: no name or size in the screen or in its accessibility text before the pick; the order differs between rounds; the pick is saved (slice 1) | Mac 16 GB: three models one after another without running out of memory. VoiceOver once |
| 6 | **Models on iPhone and iPad,** reading the Mac's | `app/Sources/iOS/MenuView.swift`, `PhoneRootView.swift`, `Models.swift` | Simulator pictures at 375 and 390 wide, largest text | iPhone with a Mac: change the model, hear it |
| 7 | **Pace for every model** | `Audio.swift`, `Export.swift`, `SpeakScreen.swift`, `Reader.swift` (word marks) | Test: length changes by the rate, pitch does not; word marks scale; the saved file equals what was heard | By ear, in two languages that differ, such as English and one more |
| 8 | **Style panel.** Feel, Voice, Sound, per model | `SpeakScreen.swift`, `Components.swift` (StyleMenu goes), `models.py`. First run the check on the bench branch: each style against none, likeness lost, words still right, does Sound work with the words | Test: a model without styles is never sent one. Only styles that passed are in `styles.checked` | By ear, two languages |
| 9 | **Updates, and the check on iPhone.** Banner once per version; the four measures in Swift | `AppModel.swift`, `Components.swift` (Banner), `Standalone.swift`, `registry.py` | Tests: nothing shows during work, "Not now" holds for that version, silent in TestFlight. Swift and Python give the same measures for the same files | iPhone: App Store opens at the app. Needs a released newer version to see in full |
| **10** | **Clone on an iPhone alone, English.** Pocket TTS, Core ML | new `app/Sources/iOS/LocalVoice.swift`, `Standalone.swift`, `Models.swift`, `project.yml` (FluidAudio), registry entry, `PRIVACY.md`, `README.md`, `docs/review-notes.md` | Before any screen: one iPhone test for memory, seconds per sentence, heat and likeness with the bench. Stop here if it is not good enough. Then: a language it does not speak is never offered; works in flight mode | All of it. At least the oldest iPhone we support and a new one |
| 11 | **Real resume,** then the word Pause | `registry.py` | Test: cut at 60%, go on, the hash is right, and no byte is fetched twice | Mac: real network loss |

Order: 1, 2, 3, 4, 5, 6 is 0.2.0. 7 to 11 may ship in any order after 4. The phone test at the top of slice 10 takes little and can run early, because it decides whether the rest of that slice is worth doing.

## Notes for the builder

- The engine's `chatterbox` adapter asks Hugging Face for a second repository each time it loads, without a fixed version. Slice 3 has to give it the local copy, or Chatterbox breaks offline. Its real size is 3.2 GB; the README says 2.6.
- The Hugging Face folder is shared with other programs. Remember what Vocula fetched, and tick only that in the clean-up.
- Measurements enter the registry by pull request from the bench, with method, language, device, version and date. The schema refuses a bare number.
- Billing is untouched, except that one comparison counts as one free clip on iPhone. That line needs a second reader.
- Slice 10: Pocket TTS is CC-BY-4.0. Kyutai has to be named on the model page, and its terms ask for consent of the person whose voice is copied. Kyutai asks for an account before it gives out its cloning weights, while the Core ML copies are open. Read the terms before shipping a link to a copy.

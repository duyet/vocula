# Blood

An experiment: the parts of Vocula that are plain computation, written in
[Blood](https://github.com/anomalyco/blood) and compiled to native code. The app stays in Swift and
the engine in Python. Both call the same library through its C interface.

Measured on an Apple Silicon Mac with macOS 27, the command line tools (no Xcode), and Blood
0.0.30, in January 2027. Blood is pre-alpha and says it keeps no backward compatibility before 1.0.

## What runs in Blood

| Rule | Source | Called by |
| --- | --- | --- |
| Take measurement: level, noise, clipping, score, silence trimming | `core/audio.blood` | Engine |
| "Did anybody speak" and resampling | `core/audio.blood` | Engine |
| Sentence chunking, language guess from the script | `core/text.blood` | Engine |
| Choosing the reference takes | `core/takes.blood` | Engine |
| Level bars, waveform peaks, the WAV sent while recording | `core/meter.blood` | Mac app built by `app/build.sh` |

Everything else stays as it was: SwiftUI, audio capture and playback, effects and export
(AVFoundation), speech recognition and language detection (Apple frameworks), pairing and
certificate pinning, the HTTP service and MCP server, voice storage, and the model itself (MLX on
the GPU).

The iPhone and iPad app and the Mac app built with Xcode (TestFlight) do **not** use Blood. They
run the Swift in `app/Sources/Shared/Meter.swift`. The Python rules also remain: they are what the
parity test compares with, and what an installed engine (`uv tool install`) runs, because it has no
library. `GET /health` says which one is running: `"core": "blood"` or `"python"`.

## Build and check

```sh
core/build.sh          # Downloads the pinned compiler (130 MB, SHA-256 checked) and builds the library.
app/build.sh           # Runs core/build.sh, then links the Mac app with the static library.
core/tests/parity.sh   # The Blood core against the app's Swift.
cd engine && uv run python -m unittest discover -s ../core/tests   # Against the engine's Python.
```

`core/build.sh` writes `core/build/`: `libvocula_core.a` (Swift), `libvocula_core.dylib` (Python,
through `ctypes`) and `vocula_core.h`. `BLOOD=/path/to/blood` uses another compiler and
`VOCULA_CORE=off` makes the engine run its Python.

Parity: frame loudness is the same to the last bit as numpy's on 107,080 frames, and resampling
output is identical. Measurements agree within 0.00002, with the same score, issue and trim points.
Chunking, take choice and the language guess give the same results, the last for every Unicode
character. The language table is generated from the Python patterns by `core/tools/gen_tables.py`;
run it again when they change.

## Platforms

"Run" means a program built with this library or its rules ran and gave the expected result.

| Target | Result on this Mac | Still needed |
| --- | --- | --- |
| macOS arm64 | Executable, static and dynamic library: **run** (from Swift, Python and on its own) | macOS 14.4 or later |
| macOS x86_64 | Executable and dynamic library: **run** under Rosetta. Static library: **not offered** | |
| Mac Catalyst arm64 | Static library: **run**, linked into a C program (iOS 17.4 minimum) | |
| WebAssembly (`wasm32-unknown`, `wasm32-wasi`) | Library and WASI executable: **run** in JavaScriptCore | A host for the buffers |
| iOS arm64 and simulator | **Not built**: `error: no iphoneos SDK found; install Xcode or set BLOOD_IOS_SDK` (also for `--emit ir`) | A runner with Xcode |
| tvOS, visionOS, watchOS | **Not built**: same message for their SDKs | A runner with Xcode |
| Linux x86_64 and arm64 | Static library: built (ELF objects), **not run**. Executable and shared library fail: `ld.lld: error: cannot open crti.o` | A Linux sysroot or runner |
| Linux x86_64 musl | Static library: built, **not run** | A musl system |
| Windows x86_64 and arm64 | **Fails** to link: `clang: error: unable to execute command: posix_spawn failed` | Windows with LLVM and the MSVC tools (upstream calls it experimental) |
| Android arm64 | **Not built**: `error: no complete Android NDK found` | The Android NDK |

For iOS, one probe went further: with `BLOOD_IOS_SDK` pointed at the **macOS** SDK, the compiler
wrote LLVM IR for `arm64-apple-ios17.4` and Apple clang turned all of it into arm64 objects. That
shows the code generator works for the target. It is not an iOS build: nothing was linked or run.
CI tries the real iOS build in a step that may fail without failing the run.

## Speed

Five minutes of 24 kHz audio, median of 31 runs, two rounds that agreed, on a Mac with other work
running (load about 5). A take is at most 60 seconds, so real calls take about a fifth of this.

| | Trim silence (frame loudness and bounds) | Measure a take |
| --- | --- | --- |
| numpy (the engine's code) | 2.3 ms | 12.5 ms |
| Blood | 2.0 ms | 3.1 ms |
| Swift `-O`, same algorithm | 1.6 to 1.9 ms | 4.0 ms |
| Swift with Accelerate | 1.2 ms | 3.6 ms |

Blood is **not much faster** than optimised Swift here: it is in the same range, slower than
Accelerate at trimming and a little faster at measuring. It beats numpy at measuring mostly because
the numpy code computes the frame loudness twice and allocates temporary arrays. None of this is
visible next to speech generation, which takes seconds.

Building both libraries takes about 2 seconds (the standard library ships built),
0.3 seconds after a one line change. The dynamic library is 185 KB, the static one 534 KB, and the
toolchain 227 MB on disk.

## The binding

- Only numbers, flat `repr(C)` structs and `(pointer, length)` slices cross. The caller allocates
  every output; nothing returns memory that the other side must free. Text crosses as UTF-8.
- A trap inside Blood (out of bounds, division by zero, overflow) returns zero and records a code
  for the calling thread; the process lives on. The bindings ask for it after every call and raise.
  A caller that does not ask gets a wrong zero.
- Any thread may call. Blood keeps memory per thread and frees it when the thread ends.
- The C header is generated by the compiler, with size checks for the struct.

## What blocks the rest

- **iPhone and iPad:** needs Xcode to build, which this Mac lacks, so nothing is wired. The
  compiler's minimum is iOS 17.4 and the app's is 17.0, so wiring it drops iOS 17.0 to 17.3. The
  Xcode project would also need the library added for each platform slice.
- **Mac minimum:** the compiler's floor is macOS 14.4, so the Mac app built by `app/build.sh` moved
  from 14.0 to 14.4.
- **The engine:** it exists to run MLX from Python. Moving the service into Blood would need
  bindings to MLX, which nobody has written.
- **Apple frameworks:** SwiftUI, AVFoundation, Speech, NaturalLanguage and Keychain are the app.
  Blood can call C and Objective-C, but rewriting these calls would gain nothing.
- **Text with grapheme rules:** matching the words heard against the line, and naming exported
  clips, follow Swift's idea of a character. They need the same Unicode tables to stay identical.
- **Pairing link parsing:** it guards where recordings may be sent, relies on `URLComponents`, and
  runs on iPhone. Rewriting a URL parser there is risk without gain.

## Risk

- **Age:** the repository was created on 12 December 2026. Twelve releases between 22 December and
  1 January, thousands of open issues, and outside pull requests are not accepted.
- **Change:** no backward compatibility before 1.0, by its own warning. Releases ship migration
  sheets with source and ownership rule changes. The version is pinned; upgrading is a deliberate
  step followed by the parity tests.
- **ABI:** the C interface is ordinary C. The runtime symbols (`blood_*`) and generated header may
  change between versions, which matters little while we build both sides from source.
- **Supply:** the build downloads a binary from the project's GitHub releases, pinned by SHA-256.
  The compiler is written in Blood, so building it from source needs an existing Blood binary.
- **If it stops:** the code is MIT and a saved compiler keeps working until Xcode or macOS breaks
  it. Backing out means deleting `core/`, `engine/src/vocula/core.py`, the Blood side of
  `Meter.swift` and the linker line in `Package.swift`. The Python and Swift are still there.

## Recommendation

Keep it as an experiment. It works on the Mac and matches the existing behaviour, but it does not
make the app noticeably faster and does not yet reach iPhone, so the price (a second copy of each
rule, a pre-alpha compiler in the release build, a higher minimum macOS) is more than the gain.
Look again when an iOS build has passed in CI and the language has a stable release.

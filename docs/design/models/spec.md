# Voice models in Vocula 0.2.0

What the person sees and does. Pictures: [mockups.html](mockups.html). Data: [v1.json](../../../registry/v1.json) and [v1.schema.json](../../../registry/v1.schema.json). Order of work: [build-plan.md](build-plan.md).

Three rules hold everywhere:

1. **One next thing.** A screen has one blue button.
2. **A number says who measured it.** Ours, somebody else's, or none. "Not measured yet" is a dashed empty box with no number, and never a zero.
3. **Nothing happens to a voice by itself.** A model is never changed, updated or removed without a tap.

## Where it lives

One new place: **Models**. It takes over the "Voice model" picker of the Mac's Settings.

| | iPhone alone | iPhone with a Mac | iPad | Mac |
|---|---|---|---|---|
| Model library | Settings > Voice models. Models for this iPhone | Settings > Voice models. Shows the Mac's | Sidebar > Models, above Settings. Shows the Mac's, or its own if alone | Sidebar > Models, above Settings |
| Get and remove | Here | On the Mac (as today: a phone may not start a download there) | As iPhone | Here |
| Clean up | Here | Looks only | As iPhone | Foot of Models |
| Compare | Here, once two models are on it | Yes, the Mac makes the clips | Yes | Yes |
| Styles | Speak box. Pace only | Speak box | Speak box | Speak box |
| Recording quality | The voice's recordings. "Not checked yet" until slice 9 | The voice's recordings | Recordings page | Recordings page |
| App update | App Store | App Store | App Store | GitHub, or TestFlight by itself |

On iPhone it stays in Settings: choosing a model is rare, and the first screen is for speaking.

## 1. Model library

One entry per model, not per file: VoxCPM2 is one row, and its three sizes are chosen on its page. Sections: **On this Mac**, then **More models**.

One line of controls:

- **Language**: the app's language menu, starts at "Any language".
- **Sort**: Popular, Newest, Smallest, Best measured.
- **Filter**: size, runs on, licence, measured by Vocula. Precision (4-bit, 8-bit) is on the model page, because it is a choice within a model.

"Runs on" starts at the device in use. Whatever a filter hides is said at the end: "2 hidden. Show all".

- **Popular** is the original model's downloads on Hugging Face in 30 days, with the date in the sort menu. Vocula counts nothing itself.
- **Best measured** compares only our likeness numbers of one method and one language. Everything else follows under "Not measured yet", by name. Numbers from others never sort.

### iPhone alone

Cloning on an iPhone alone is possible in **English** for now, with ready Core ML models, and not yet in the other languages. No language is put first or made the default: the page opens with what the phone can do for each language of the person's own voices, in the order of those voices, before it names a model. The mockup shows English and Vietnamese as two examples of the two kinds of line:

> **English** For My voice. Needs one download, 405 MB.
> **Another language** For Mai. No model for an iPhone speaks it yet. A Mac does it.

Then the models for this iPhone, then one row "With a Mac". A person whose voices are all in languages with no model for the phone gets **Use a Mac** as the blue button, and no download that would not help them. The speak page says the same for such a language: "This iPhone cannot say <language> in your voice. Use a Mac."

First Pocket TTS (405 MB), second Chatterbox Nano (751 MB, iOS 18). Small models for other European and Asian languages exist too, and can follow. Both are planned. They go into the registry only when the app can run them.

### States

| State | What the person sees | Next |
|---|---|---|
| First time, no model | "Your voice needs a model", the default model with its size | Get |
| No result of a filter | "No model speaks Khmer and is under 1 GB" | Clear the filter |
| Loading | The last list, at once. There is always one: a copy ships in the app | |
| Offline | The list, and "You are offline. Models on this Mac still work." Get is off | |
| Mac not reachable (phone) | The last list from the Mac, "Your Mac is not reachable" | Try again |
| Not enough space | "Needs 2.5 GB, and 1.1 GB is free". Checked before the download, with 1 GB to spare | Clean up |
| Not enough memory | "Needs a Mac with 32 GB of memory. This one has 16 GB." | none |
| Memory need unknown | "Nobody has tested how much memory it needs" on its page. Get stays on | Get |
| Downloading | Ring and "1.2 of 3.2 GB, about 4 minutes left" | the square stops it |
| Checking | "Checking the files" | |
| Stopped, or the app was closed | "Stopped. The large file starts again next time." | Get |
| Connection lost | "The connection was lost. Nothing is broken." | Try again |
| A file is wrong | "A file is not what we expected, so it was removed." | Try again |
| Ready | | Hear it in my voice |
| In use | "Speaks for My voice and Mai" | |
| Update available | "A newer version, 2.5 GB. Yours works until you change." | Update |
| No longer offered | "No longer offered: its licence changed. Your copy still works." Gone from the list if it is not downloaded | Remove |
| Not for commercial use | A tag, and "For your own use only", before the download. Not shown on iPhone and iPad | Get |
| Needs a newer app or iOS | "Needs Vocula 0.3.0 or newer", "Needs iOS 18" | Update |
| Does not speak a voice's language | "Does not speak <language>, which Mai uses" | Get |
| Not measured | "Not measured yet" in a dashed box | |

The button says **Stop**, never Pause: today a large file starts again from zero. "Pause" comes with real resume (slice 11).

Models marked non-commercial are left out on iPhone and iPad because Vocula sells unlimited clips there. An unknown licence value counts as non-commercial.

## 2. Model page

From top to bottom: name and one sentence, sizes as chips, one action, good for and not good for, measured by Vocula, measured by others, languages, licence with its credit line, maker, engine.

The action follows the state: **Get, 3.2 GB**, then **Hear it in my voice**, then a plain "Speaks for My voice".

**Measured by Vocula**

- Likeness is a mark on a scale with two grey parts: what other people score (0.06 to 0.15) and what two real recordings of one person score (0.65 to 0.86). A bare 0.76 says nothing to a reader. The mark slides in from "other people" once.
- Right words as "8 of 8 sentences". Speed as "10 s of speech takes 15 to 20 s".
- One line says when, on which device, with how many speakers, in which language, and what is not measured.
- Speed on this device comes from the person's own clips. The engine already returns both times.

Today only VoxCPM2 8-bit in English has such numbers. Another size of the same model does not borrow them.

**Measured by others** is its own box: a plain number, its source, no scale and no mark. Their scale differs from ours, and the box says so. A maker's number about its own model reads "says its maker". All numbers of the survey are of this kind. (VoxCPM2's likeness in one language is left out of the example: the survey gives it as 76.0 in one table and 80.0 and 83.3 in another.)

**Engine** is a line to read ("MLX, chosen by Vocula"). Vocula picks the fastest one that works for each build and device. A person cannot judge that choice, so there is no picker.

## 3. Download

Checked first: space, memory, licence, app version. Then the files named in the registry, at a fixed revision, into a temporary folder; then size and SHA-256 of each; then the model appears. Nothing half-done can be chosen. One download at a time, and a second waits. Speaking goes on meanwhile.

On an iPhone alone the download has a page of its own, because nothing else can happen yet: the grey drop takes its colour as the bytes arrive.

## 4. Clean-up

Each row: name, what it is for, last used, size. The list has models, the speech model, unfinished downloads and old versions.

- Ticked at first: unfinished downloads, old versions, and models that no voice uses. Not the speech model.
- The button counts: "Free 2.9 GB". At nothing: "Nothing to free", off.
- Ticking a model that a voice uses says "My voice will use VoxCPM2 8-bit instead". The last model: "You cannot speak in your voice until you get one again".
- "Your voices, recordings and clips stay. You can get a model again at any time."
- Downloads on a Mac may be shared with other programs. If Vocula did not fetch it, the row says "Other apps may use it" and is not ticked.
- While a clip is being made its model cannot be removed. If removing fails, the row stays with the reason, and the number counts only what is really gone.

## 5. Compare

"Which sounds most like you?" The same voice and sentence, across two to four models that are on the device.

1. Choose a sentence, own or ours, in a language that all chosen models speak. A model that does not is left out, with the reason.
2. Clips are made one after another, each shown as it is ready. The engine holds one model at a time, so this takes a while: "Making B, 2 of 3".
3. Listen blind. Letters in a random order, the same loudness, no size, no time. Above them, a real recording of the person: memory of one's own voice is poor.
4. Pick A, B, C or "The same". Only then does **Show the names** turn on.
5. The letters turn into names, the pick moves up. **Use it for My voice**, or **Another sentence**.

The picks are counted: "VoxCPM2 8-bit 2, Chatterbox 1. One sentence is luck, three are a choice." After "The same", it suggests the smallest. Picks stay on the device.

States: fewer than two models ("Get a second model to compare"), one model failed (the others stay, "C could not say this"), stopped (finished clips stay), offline (works), a voice without words (Qwen3-TTS is left out: "needs the words of your recordings"). On iPhone one comparison counts as one free clip.

**The voice keeps its model.** `voice.json` gets a `model`, and the app, the phone and the MCP tools all use it. Today the choice is lost when the Mac app quits, and the phone never sees it.

## 6. Styles

The Style button opens a panel inside the speak box. One choice per line, and they combine.

| Line | Choices | Made by | Works with |
|---|---|---|---|
| Pace | Slower, Normal, Faster | Vocula, by stretching time without changing pitch | every model |
| Feel | Calm, Cheerful, Serious, Humble, Excited | the model | VoxCPM2 |
| Voice | Full, Quiet, Whisper | the model | VoxCPM2 |
| Sound | Sigh, Laugh, put into the text | the model | VoxCPM2 |
| Own words | "tired, but kind" | the model | VoxCPM2 |

- A line appears only if the maker of the voice's model describes it. Otherwise: "Chatterbox takes no style. VoxCPM2 does. **Change the model**". Pace always stays.
- Until we have checked them by ear and by number, the panel says so. A style that fails the check goes away.
- **The cost is said where it is chosen.** VoxCPM2 follows a direction only when it copies the voice without the words of the recordings, and that sounds less like the person. Pace and Sound alone do not say this. Whether Sound works with the words is part of the check.
- **Breathing:** no small model has a control for it. The nearest real thing is Sigh. There is no "Breathy" button; a person can still write it in own words.
- "Squishy" is most likely the squeaky voice, which exists: the Chipmunk effect on a finished clip.
- Changing to a model without styles keeps the text, takes the Sound marks out and says so.

## 7. Recording quality

What the engine really does: it measures loudness, noise, clipping and length, and then gives a score to 100. A recording without a fault nearly always gets 80 or more, and nobody has tested whether the score predicts a good copy. So the score leaves the screen; the words and the measures stay.

**Per recording**

| Word | When | What to do |
|---|---|---|
| Clean | no fault, voice 30 dB or more over the noise | nothing |
| Some noise | no fault, 20 to 30 dB | "Record that one again" |
| Not used | too quiet, clipping, under 2 s, or under 20 dB | the engine's own sentence |
| Not checked yet | made on an iPhone alone | never shown as 0 |

A tap shows the four measures with their good range in grey.

**Per voice**, a strip shows **what the model hears**: the recordings the engine really picks for the language, each as wide as it is long, up to 18 s. Noisy parts are grey. The others are "Spare" or "Not used". This explains more than a score: many people record ten lines and never learn that three are used.

**One next step**, the first that applies:

1. no usable recording: Record;
2. under 5 s: "Read one more line";
3. under 12 s: "A little more makes it better";
4. a used recording has no words: "Write down what you say here". One without words makes the model ignore the words of all of them;
5. a used recording is noisy: "Record that one again";
6. nothing to fix: Hear it.

Vocula does not notice echo, music, a second person, or wrong words, and the page says it: "listen once yourself".

## 8. Updates

One banner, never a window on top. It appears only when nothing is being made, recorded, read, sent or downloaded. One at a time, the app first. **Not now** is for good for that version. Settings always shows the version and whether a newer one exists.

| | Says | Button |
|---|---|---|
| Mac app | "Vocula 0.2.1 is out." | See what is new (the GitHub release) |
| Mac app from TestFlight | nothing, TestFlight does it | |
| Mac engine older than the app | "The engine needs an update" | Copy the command |
| iPhone, iPad | "Vocula 0.2.1 is in the App Store." | Update |
| New model | "A new model speaks <language>: ..." Only if it speaks a language of the person's voices and runs on the device | See it |
| New version of a model in use | In its row, no banner. "It may sound a little different. Compare first." The old files stay until the person chooses | Update |

If the check fails, nothing is shown.

An iPhone or iPad learns its newest version from Apple's public lookup, once a day, by the app's id. For an iPhone alone this would be its first request without a tap. README says "Network: Not used", so this waits for the owner's yes, and both README and PRIVACY change with it.

## 9. How the apps read the registry

**Address.** `https://raw.githubusercontent.com/duyet/vocula/main/registry/v1.json`, fixed in the code. Changes come by pull request, and a check validates them.

**Who asks.** The engine on the Mac; the app, the phone and the MCP tools ask the engine. An iPhone alone uses the copy inside the app: a new model for it needs new code anyway. So it does not ask GitHub at all.

**When.** Once a day, and when Models opens if the copy is older than an hour. With `If-None-Match`, 10 s limit, 1 MB limit, no redirect to another host.

**What the request tells.** The fixed name "Vocula" as the program. No version, device, language, voice, cookie or token. Hugging Face downloads run without the login token and usage reports that its library would otherwise send. GitHub and Hugging Face see an IP address, as with any download; PRIVACY has to say that.

**Which copy counts.** The newest valid one of: fetched, last good, shipped in the app. A lower `serial` is refused, so an old file cannot bring back a withdrawn model. A file that fails validation is dropped whole.

**Newer formats.** Unknown fields are ignored. An unknown `adapter`, `runtime` or `kind` shows the model as "Needs a newer Vocula", without a download. An unknown licence value means non-commercial. A change that would break old apps gets a new file, `v2.json`, and `v1.json` stays.

**Files.** Each has a repository, a 40-character commit, a size and a SHA-256. Only listed files are fetched. Today the engine fetches whatever the newest version of a repository holds, Python files included.

**Why an entry can never run code or change settings.** The file is public, and one wrong merge reaches every Mac within a day. So it may only describe:

- `adapter` is a name. The code for it is already in the app, or the model cannot be used.
- The code keeps its own list of allowed Hugging Face owners. A hash in the registry proves that a file is the one the entry means, not that it is good.
- Only data formats: safetensors, JSON, text, token models, and compiled Core ML. No Python, no pickle.
- No commands, no addresses, no default model, no settings. Links are built by the app from a version or a page name in this repository.
- All text is shown as plain text.

A signature on the file is left for later: it protects only if the key is kept apart from the repository.

## What was cut, and why

| Cut | Why |
|---|---|
| Paste any Hugging Face address | Needs code per model, skips the licence and the hash, and most would fail. Ask for a model by an issue instead |
| Choosing the engine | No person can judge it. Shown, not asked |
| An update window, and updating itself | The window interrupts. The app is not notarized, so it must not replace itself |
| Search | Three models |
| Stars, reviews, our own counts | Would need a server and would track people |
| One score for the voice | False precision, see 7 |
| A separate breathing button | No model has it |
| Starting a Mac download from the phone | Today's rule; 3 GB on somebody's Mac is a decision to make there. The owner may change it |
| Pause | Not true until downloads can resume |
| Comparing all sizes at once | Four clips is the most a person can hold in mind |

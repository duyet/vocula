# Review notes

A full code review and the fixes that followed.

## Fixed

| Problem | Fix |
|---|---|
| Concurrent requests shared one reference file and could read each other's | The reference is built on the worker |
| Recording during an upload could lose a take or give it the wrong line | One upload at a time; the line and replaced take are noted at recording time |
| Redoing a take in the other language jumped to line 1 | Only the language picker resets the line |
| A pending redo survived a change of voice or language | Both now drop it |
| Text without `. ! ?` and a space was never split | Also splits after `。！？`, then at commas, spaces or the length limit |
| A running job could be forgotten, so turning iPhone access off missed it | Only finished jobs are forgotten |
| "Xin chào" read as English, French as Vietnamese | Narrower letters plus a few common words |
| A release tag could differ from the engine version | The release workflow fails if they differ |
| Switching Macs could show "no longer paired" | Errors from the old Mac are ignored |
| A clip vanishing mid-cleanup could stop idle unloading | The error is ignored |
| "Hear a test sentence" erased the typed draft | The draft is kept |

## Second pass

| Problem | Fix |
|---|---|
| A new test expected the wrong clip name | Expectation corrected |
| Demo recordings stayed after leaving the demo | Removed on leaving and on launch |
| Stop in the demo showed an error banner | Treated as a cancel |
| A sentence with nothing to say could stall the demo | Skipped |
| Vietnamese written only with `â ê ô` read as English | More common words |
| Unpairing while collecting a dropped job could crash | Generation is cancelled first |
| Deleting a take being redone broke later recordings | The redo is dropped |
| A new recording discarded a take that had not uploaded | All unsent takes are kept |
| Deleting a take mid-speech removed the reference in use | One temporary reference per request |
| The demo said it was waiting for the engine | Says "Speaking…" |
| A retried upload could store a take twice | The engine keeps one |
| A redo chosen or dropped mid-recording changed which take was replaced | Noted when recording starts |
| Chinese and Japanese gained spaces when rejoined | No space after their punctuation |

## Left as is

- A `narrate` that fails partway needs `overwrite` to retry. This protects existing files.
- A retry still replaces the take it was recorded for, even after changing voice or language.

## To check by hand

Swift tests cover pairing links, export effects, redo and the demo model, not the screens. On a Mac and an iPhone:

1. Record a line, then press record again at once: it should ask you to wait.
2. In Teach, redo a take in the other language: its own line should show.
3. Type a draft, then use "Hear a test sentence": the draft should remain.
4. Switch to another Mac while speech is generating: no "no longer paired" banner.

## Before the next release

Change the version in `engine/pyproject.toml` and `engine/src/vocula/__init__.py` (and run `uv lock`) to match the tag.

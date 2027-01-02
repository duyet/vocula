import hashlib
import inspect
import io
import json
import os
import socket
import ssl
import subprocess
import tempfile
import threading
import time
import unittest
import urllib.error
import urllib.request
from pathlib import Path
from unittest import mock
from urllib.parse import parse_qs, urlsplit

import anyio
import numpy as np
import soundfile as sf

from vocula import client, downloads, mcp_server, service, share
from vocula.audio import speech_input
from vocula.models import Cancelled, Engine, split_text
from vocula.refcache import EXPECTED, MAX_ENTRIES, cache_reference_encoding
from vocula.registry import SHIPPED, read, specs
from vocula.voices import Library, VoiceError, detect_language


def wav(seconds=5.0, level=0.2, noise=0.0005, rate=48000) -> bytes:
    """A tone with silence either side, standing in for a spoken line."""
    random = np.random.default_rng(0)
    t = np.arange(int(seconds * rate)) / rate
    silence = np.zeros(rate // 2)
    samples = np.concatenate([silence, level * np.sin(2 * np.pi * 200 * t), silence])
    samples = samples + random.normal(0, noise, len(samples))
    buffer = io.BytesIO()
    sf.write(buffer, samples.astype("float32"), rate, format="WAV")
    return buffer.getvalue()


def install(state, *names):
    """Put models on this Mac: files of the right size, which take no space."""
    for part in (part for name in names for part in state.registry.specs[name].parts):
        for file in part.files:
            path = downloads.root() / part.name / "snapshots" / part.revision / file.path
            path.parent.mkdir(parents=True, exist_ok=True)
            with open(path, "wb") as content:
                content.truncate(file.size)
        downloads._write(downloads.root() / part.name / "refs" / "main", part.revision)


class LibraryTest(unittest.TestCase):
    def setUp(self):
        self.tmp = tempfile.TemporaryDirectory()
        self.addCleanup(self.tmp.cleanup)
        self.library = Library(Path(self.tmp.name))
        self.voice = self.library.create("Me", consent=True)["id"]

    def test_cloning_needs_consent(self):
        with self.assertRaises(VoiceError):
            self.library.create("Someone else", consent=False)

    def test_bad_takes_are_never_cloned_from(self):
        view = self.library.add_take(self.voice, wav(level=0.002), "too quiet")
        self.assertFalse(view["ready"])
        with self.assertRaises(VoiceError):
            self.library.reference(self.voice, "en", Path(self.tmp.name))

    def test_reference_prefers_target_language_and_stays_short(self):
        for text in ["one", "two", "three", "four"]:
            self.library.add_take(self.voice, wav(seconds=6), text)
        view = self.library.add_take(self.voice, wav(seconds=6), "Chào buổi sáng")
        vietnamese = view["takes"][-1]["id"]
        self.assertEqual(view["reference"]["vi"][0], vietnamese)
        self.assertNotIn(vietnamese, view["reference"]["en"])
        path, _ = self.library.reference(self.voice, "en", Path(self.tmp.name))
        self.assertLessEqual(sf.info(path).duration, 19)

    def test_the_apps_show_the_recordings_that_are_really_joined(self):
        for seconds, text in [(4, "one"), (7, "two"), (5, "three"), (6, "four")]:
            view = self.library.add_take(self.voice, wav(seconds=seconds), text)
        takes = {t["id"]: t for t in view["takes"]}
        shown = [takes[i] for i in view["reference"]["en"]]
        path, transcript = self.library.reference(self.voice, "en", Path(self.tmp.name))
        self.assertEqual(transcript, " ".join(t["transcript"] for t in shown))
        pauses = 0.25 * (len(shown) - 1)
        self.assertAlmostEqual(sf.info(path).duration, sum(t["quality"]["seconds"] for t in shown) + pauses, delta=0.05)
        # And the measures they explain a recording with.
        self.assertLessEqual({"seconds", "level_db", "snr_db", "clipped", "issue"}, set(shown[0]["quality"]))

    def test_partial_transcript_is_dropped(self):
        self.library.add_take(self.voice, wav(), "has words")
        self.library.add_take(self.voice, wav(), "")
        _, transcript = self.library.reference(self.voice, "en", Path(self.tmp.name))
        self.assertIsNone(transcript)

    def test_ids_cannot_escape_the_library(self):
        with self.assertRaises(VoiceError):
            self.library.delete("../..")

    def test_a_retried_upload_is_kept_once(self):
        self.library.add_take(self.voice, wav(), "hello")
        self.library.add_take(self.voice, wav(seconds=6), "again")
        view = self.library.add_take(self.voice, wav(), "hello")
        self.assertEqual([t["transcript"] for t in view["takes"]], ["again", "hello"])


def recording(*parts, rate=24000, noise=0.0005) -> bytes:
    """Tones and pauses in turn: ("say", 4) is four seconds of voice, ("rest", 1) one of room."""
    t = lambda seconds: np.arange(int(seconds * rate)) / rate
    samples = np.concatenate(
        [(0.2 if kind == "say" else 0.0) * np.sin(2 * np.pi * 200 * t(seconds)) for kind, seconds in parts]
    )
    samples = samples + np.random.default_rng(0).normal(0, noise, len(samples))
    buffer = io.BytesIO()
    sf.write(buffer, samples.astype("float32"), rate, format="WAV")
    return buffer.getvalue()


class UploadTest(unittest.TestCase):
    def setUp(self):
        self.tmp = tempfile.TemporaryDirectory()
        self.addCleanup(self.tmp.cleanup)
        self.library = Library(Path(self.tmp.name))
        self.voice = self.library.create("Me", consent=True)["id"]

    def takes(self):
        return self.library.get(self.voice)["takes"]

    def test_a_long_file_becomes_takes_cut_at_its_pauses(self):
        parts = [("rest", 1)] + [("say", 6), ("rest", 0.8)] * 5
        added, left_out = self.library.add_upload(self.voice, recording(*parts), "vi", "talk.m4a")
        self.assertEqual((added, left_out), (5, []))
        for take in self.takes():
            self.assertAlmostEqual(take["quality"]["seconds"], 6.3, delta=0.4)
            self.assertEqual((take["language"], take["source"]), ("vi", "talk.m4a"))

    def test_speech_without_a_pause_is_still_kept_short(self):
        # Words run together: the gaps are too short to cut at.
        parts = [("rest", 1)] + [("say", 0.94), ("rest", 0.06)] * 40 + [("rest", 1)]
        added, _ = self.library.add_upload(self.voice, recording(*parts))
        self.assertGreaterEqual(added, 4)
        self.assertTrue(all(take["quality"]["seconds"] <= 12.4 for take in self.takes()))
        self.assertAlmostEqual(sum(t["quality"]["seconds"] for t in self.takes()), 40, delta=1.5)

    def test_short_phrases_are_joined_not_dropped(self):
        parts = [("rest", 1)] + [("say", 1.2), ("rest", 0.5)] * 6
        added, left_out = self.library.add_upload(self.voice, recording(*parts))
        self.assertEqual((added, left_out), (1, []))

    def test_a_noisy_file_fails_the_same_check_as_a_noisy_take(self):
        added, left_out = self.library.add_upload(
            self.voice, recording(("rest", 1), ("say", 6), ("rest", 1), noise=0.05)
        )
        self.assertEqual(added, 0)
        self.assertIn("Background noise", left_out[0])
        self.assertEqual(self.takes(), [])

    def test_the_words_written_down_are_kept_with_their_language(self):
        self.library.add_upload(
            self.voice, recording(("rest", 1), ("say", 5), ("rest", 1)), "en", "a.wav",
            lambda samples, rate: ("Xin chào.", "vi"),
        )
        self.assertEqual((self.takes()[0]["transcript"], self.takes()[0]["language"]), ("Xin chào.", "vi"))

    def test_the_same_file_twice_is_kept_once(self):
        clip = recording(("rest", 1), ("say", 5), ("rest", 1))
        self.library.add_upload(self.voice, clip)
        self.assertEqual(self.library.add_upload(self.voice, clip), (0, ["Already added."]))
        self.assertEqual(len(self.takes()), 1)

    def test_a_picked_language_is_not_overruled_by_the_words(self):
        self.library.add_upload(
            self.voice, recording(("rest", 1), ("say", 5), ("rest", 1)), "fr", "a.wav",
            lambda samples, rate: ("Bonjour.", ""),
        )
        self.assertEqual(self.takes()[0]["language"], "fr")

    def test_the_words_of_a_take_can_be_corrected(self):
        self.library.add_upload(self.voice, recording(("rest", 1), ("say", 5), ("rest", 1)))
        take = self.takes()[0]["id"]
        self.library.set_transcript(self.voice, take, "  The right words. ")
        self.assertEqual(self.takes()[0]["transcript"], "The right words.")

    def test_too_much_audio_is_refused(self):
        with self.assertRaisesRegex(VoiceError, "at most 5 minutes"):
            self.library.add_upload(self.voice, recording(("say", 301), rate=8000))


class UploadRouteTest(unittest.TestCase):
    def setUp(self):
        tmp = tempfile.TemporaryDirectory()
        self.addCleanup(tmp.cleanup)
        patcher = mock.patch.dict("os.environ", {"VOCULA_HOME": tmp.name})
        patcher.start()
        self.addCleanup(patcher.stop)
        self.state = service.State()
        self.voice = self.state.library.create("Me", consent=True)["id"]

    def upload(self, stt: str, words=("Hello.", "en")):
        clip = recording(("rest", 1), ("say", 5), ("rest", 1))
        with (
            mock.patch.object(self.state, "stt_status", return_value={"state": stt}),
            mock.patch.object(self.state.engine, "transcribe", return_value=words) as heard,
        ):
            query = {"language": ["en"], "name": ["talk.wav"]}
            return service.route(self.state, "POST", f"/voices/{self.voice}/uploads", query, clip), heard

    def test_words_are_written_down_when_the_speech_model_is_here(self):
        result, heard = self.upload("ready")
        self.assertEqual((result["added"], result["words"], result["left_out"]), (1, True, []))
        self.assertEqual(result["voice"]["takes"][0]["transcript"], "Hello.")
        samples = heard.call_args.args[0]
        self.assertAlmostEqual(len(samples) / 16000, 5.3, delta=0.4)  # Resampled for Whisper.

    def test_an_upload_never_starts_the_speech_model_download(self):
        result, heard = self.upload("missing")
        self.assertEqual((result["added"], result["words"]), (1, False))
        self.assertEqual(result["voice"]["takes"][0]["transcript"], "")
        heard.assert_not_called()


class TextTest(unittest.TestCase):
    def test_long_scripts_split_at_sentences_and_lose_nothing(self):
        text = "This is a sentence. " * 40
        chunks = split_text(text)
        self.assertTrue(all(len(c) <= 220 and c.endswith(".") for c in chunks))
        self.assertEqual(" ".join(chunks), text.strip())


    def test_text_without_sentence_breaks_is_still_split(self):
        words = " ".join(["word"] * 300)
        for text, gap in [(words, " "), ("x" * 900, ""), ("你好世界。" * 100, ""), ("你好，世界" * 100, "")]:
            chunks = split_text(text)
            self.assertTrue(all(0 < len(c) <= 220 for c in chunks))
            self.assertEqual(gap.join(chunks), text)

    def test_vietnamese_is_told_apart_from_french(self):
        for text in ["Xin chào", "Chào buổi sáng", "Tôi là Nam", "hôm nay", "anh yêu em", "trên cây"]:
            self.assertEqual(detect_language(text), "vi", text)
        for text in ["Our château has a crêpe stand.", "Voilà, à côté.", "Hello there"]:
            self.assertEqual(detect_language(text), "en", text)


class SharedStateTest(unittest.TestCase):
    """The app, a phone and Claude Code can all ask at once."""

    def setUp(self):
        tmp = tempfile.TemporaryDirectory()
        self.addCleanup(tmp.cleanup)
        patcher = mock.patch.dict("os.environ", {"VOCULA_HOME": tmp.name})
        patcher.start()
        self.addCleanup(patcher.stop)
        self.state = service.State()
        install(self.state, "voxcpm2-8bit")

    def test_queued_requests_keep_their_own_reference(self):
        voice = self.state.library.create("Me", consent=True)["id"]
        self.state.library.add_take(voice, wav(level=0.2), "hello there")
        self.state.library.add_take(voice, wav(level=0.4), "chào buổi sáng")
        gate, heard = threading.Event(), {}

        def speak(spec, text, ref, transcript, *rest):
            gate.wait(5)
            heard[text] = (transcript, sf.read(ref)[0].tobytes())
            return np.zeros(100, "float32"), 48000, []

        self.state.engine.speak = speak
        threads = [
            threading.Thread(target=self.state.speak, args=({"voice": voice, "text": text},))
            for text in ("English.", "Tiếng Việt.")
        ]
        for thread in threads:
            thread.start()
        time.sleep(0.5)  # Long enough for a second request to overwrite a shared file.
        gate.set()
        for thread in threads:
            thread.join()
        self.assertTrue(heard["English."][0].startswith("hello"))
        self.assertTrue(heard["Tiếng Việt."][0].startswith("chào"))
        self.assertNotEqual(heard["English."][1], heard["Tiếng Việt."][1])

    def test_deleting_takes_mid_speech_leaves_the_reference_until_it_ends(self):
        voice = self.state.library.create("Me", consent=True)["id"]
        take = self.state.library.add_take(voice, wav(), "hello")["takes"][0]["id"]
        seen = []

        def speak(spec, text, ref, *rest):
            service.route(self.state, "DELETE", f"/voices/{voice}/takes/{take}", {}, b"")
            seen.extend([Path(ref), Path(ref).is_file()])
            return np.zeros(100, "float32"), 48000, []

        self.state.engine.speak = speak
        self.state.speak({"voice": voice, "text": "Hi."})
        self.assertTrue(seen[1])
        self.assertFalse(seen[0].exists())

    def test_running_jobs_are_never_forgotten(self):
        running = self.state.job("job-running0", remote=True)
        for number in range(service.KEPT_JOBS * 2):
            self.state.job(f"job-done-{number:03d}")["done"] = True
        self.state.job("job-latest00")
        self.assertLessEqual(len(self.state.jobs), service.KEPT_JOBS)
        self.state.stop_remote_jobs()
        self.assertTrue(running["stop"].is_set())


class VoiceModelTest(unittest.TestCase):
    """A voice keeps the model chosen for it, for the app, a phone and Claude Code alike."""

    def setUp(self):
        tmp = tempfile.TemporaryDirectory()
        self.addCleanup(tmp.cleanup)
        patcher = mock.patch.dict("os.environ", {"VOCULA_HOME": tmp.name})
        patcher.start()
        self.addCleanup(patcher.stop)
        self.start()
        self.voice = self.state.library.create("Me", consent=True)["id"]
        self.state.library.add_take(self.voice, wav(), "hello there")

    def start(self):
        """Start the service, as after a restart of the Mac."""
        self.state = service.State()
        install(self.state, "voxcpm2-8bit", "voxcpm2-4bit", "chatterbox")
        self.used = []

        def speak(spec, *rest):
            self.used.append(spec.id)
            return np.zeros(100, "float32"), 48000, []

        self.state.engine.speak = speak

    def choose(self, model):
        body = json.dumps({"model": model}).encode()
        return service.route(self.state, "POST", f"/voices/{self.voice}/model", {}, body)

    def test_the_chosen_model_speaks_after_a_restart(self):
        self.assertEqual(self.choose("chatterbox")["model"], "chatterbox")
        self.start()
        self.assertEqual(self.state.library.get("Me")["model"], "chatterbox")
        result = self.state.speak({"voice": self.voice, "text": "Hi."})
        self.assertEqual((self.used, result["model"]), (["chatterbox"], "chatterbox"))
        self.assertNotIn("note", result)

    def test_a_request_can_name_another_model_without_changing_the_voice(self):
        self.choose("chatterbox")
        self.state.speak({"voice": self.voice, "text": "Hi.", "model": "voxcpm2-4bit"})
        self.state.speak({"voice": self.voice, "text": "Hi.", "model": ""})
        self.assertEqual(self.used, ["voxcpm2-4bit", "chatterbox"])

    def test_a_phone_gets_the_model_chosen_on_the_mac(self):
        self.choose("chatterbox")
        server = share.QuickServer(("127.0.0.1", 0), service.make_handler(self.state, "phone", remote=True))
        server.authenticated = lambda connection: None
        threading.Thread(target=server.serve_forever, daemon=True).start()
        self.addCleanup(server.server_close)
        self.addCleanup(server.shutdown)
        request = urllib.request.Request(
            f"http://127.0.0.1:{server.server_address[1]}/speak",
            data=json.dumps({"voice": self.voice, "text": "Hi.", "stream": True}).encode(),
            headers={"Authorization": "Bearer phone"},
        )
        with urllib.request.urlopen(request) as response:
            self.assertEqual(json.loads(response.read().split(b"\n")[0])["model"], "chatterbox")

    def test_claude_code_gets_the_chosen_model(self):
        self.choose("chatterbox")

        def call(method, path, payload=None):
            return service.route(self.state, method, path, {}, json.dumps(payload).encode())

        with mock.patch("vocula.client.call", call):
            self.assertEqual(anyio.run(mcp_server.speak, "Hi.", "Me")["model"], "chatterbox")
            self.assertEqual(anyio.run(mcp_server.list_voices)[0]["model"], "chatterbox")

    def test_claude_code_starts_no_download(self):
        for model in ("qwen3-tts", "voxcpm2-bf16"):
            with self.assertRaisesRegex(VoiceError, "not on the Mac yet"):
                self.state.speak({"voice": self.voice, "text": "Hi.", "model": model})
        self.assertEqual((self.used, self.state.shelf.jobs, self.state.busy), ([], {}, 0))

    def test_a_voice_whose_model_is_gone_speaks_with_the_default_and_says_so(self):
        self.state.library.set_model(self.voice, "withdrawn-model")
        result = self.state.speak({"voice": self.voice, "text": "Hi."})
        self.assertEqual(result["model"], "voxcpm2-8bit")
        self.assertIn("not available any more, so VoxCPM2 8-bit is used", result["note"])
        self.assertEqual(self.state.library.get("Me")["model"], "withdrawn-model")  # In case it comes back.

    def test_a_voice_from_an_older_version_still_loads(self):
        file = Path(os.environ["VOCULA_HOME"], "voices", self.voice, "voice.json")
        self.assertNotIn("model", json.loads(file.read_text()))  # What those versions wrote.
        self.assertIsNone(self.state.library.get("Me")["model"])
        self.assertEqual(self.state.speak({"voice": self.voice, "text": "Hi."})["model"], "voxcpm2-8bit")

    def test_only_a_known_model_can_be_chosen(self):
        with self.assertRaisesRegex(VoiceError, "Unknown model"):
            self.choose("../../other")
        self.assertIsNone(self.state.library.get("Me")["model"])

    def test_an_upload_is_limited_to_what_the_chosen_model_speaks(self):
        self.choose("chatterbox")
        with self.assertRaisesRegex(VoiceError, "Chatterbox cannot speak 'vi'"):
            self.state.upload(self.voice, wav(), "vi", "talk.wav")


class CompareTest(unittest.TestCase):
    """One text in one voice by several models, in the order the app asks for."""

    def setUp(self):
        tmp = tempfile.TemporaryDirectory()
        self.addCleanup(tmp.cleanup)
        patcher = mock.patch.dict("os.environ", {"VOCULA_HOME": tmp.name})
        patcher.start()
        self.addCleanup(patcher.stop)
        self.state = service.State()
        install(self.state, "voxcpm2-8bit", "qwen3-tts", "chatterbox")
        self.voice = self.state.library.create("Me", consent=True)["id"]
        self.state.library.add_take(self.voice, wav(), "hello there")
        self.used, self.events, self.stop = [], [], threading.Event()

        def speak(spec, text, *rest):
            self.used.append((spec.id, text))
            return np.zeros(100, "float32"), 48000, []

        self.state.engine.speak = speak

    def compare(self, *models):
        body = {"voice": self.voice, "text": "Hi.", "language": "en", "models": list(models)}
        return self.state.compare(body, self.events.append, self.stop)

    def test_each_model_says_it_in_the_order_asked(self):
        self.compare("chatterbox", "voxcpm2-8bit", "qwen3-tts")
        self.assertEqual(self.used, [("chatterbox", "Hi."), ("voxcpm2-8bit", "Hi."), ("qwen3-tts", "Hi.")])
        self.assertEqual([(e["event"], e["index"]) for e in self.events], [("clip", 0), ("clip", 1), ("clip", 2)])
        self.assertEqual(len({e["path"] for e in self.events}), 3)
        for event in self.events:
            self.assertIsNotNone(service.audio_file(event["path"]))
            self.assertEqual(Path(event["path"]).parent.name, "stream")  # Deleted after a while, unlike outputs.
        self.assertIsNone(self.state.library.get("Me")["model"])  # Listening chooses nothing.

    def test_one_that_fails_leaves_the_others(self):
        self.state.library.set_transcript(self.voice, self.state.library.get("Me")["takes"][0]["id"], "")
        self.compare("qwen3-tts", "voxcpm2-4bit", "chatterbox")  # Without its words, and not on the Mac.
        self.assertIn("needs takes with transcripts", self.events[0]["error"])
        self.assertIn("is not on the Mac yet", self.events[1]["error"])
        self.assertEqual(self.used, [("chatterbox", "Hi.")])
        self.assertIn("path", self.events[2])
        self.assertEqual(self.state.shelf.jobs, {})  # No download either.

    def test_stopping_keeps_the_clips_that_are_done(self):
        def emit(event):
            self.events.append(event)
            self.stop.set()

        with self.assertRaises(Cancelled):
            self.state.compare({"voice": self.voice, "text": "Hi.", "models": ["chatterbox", "qwen3-tts"]}, emit, self.stop)
        self.assertEqual((len(self.events), len(self.used)), (1, 1))

    def test_a_stop_that_comes_before_its_request_still_stops_it(self):
        service.route(self.state, "POST", "/cancel", {}, b'{"job": "job-1234abcd"}')  # The phone left at once.
        job = self.state.job("job-1234abcd")
        with self.assertRaises(Cancelled):
            self.state.compare({"voice": self.voice, "text": "Hi.", "models": ["chatterbox", "qwen3-tts"]}, self.events.append, job["stop"])
        self.assertEqual((self.events, self.used), ([], []))
        self.assertFalse(self.state.job("job-1234abcd")["stop"].is_set())  # A name is stopped once.

    def test_no_model_can_be_removed_before_its_turn(self):
        def speak(*_):
            try:
                self.state.remove("qwen3-tts", ["model"])
            except VoiceError as error:
                refused.append(str(error))
            return np.zeros(100, "float32"), 48000, []

        refused = []
        self.state.engine.speak = speak
        self.compare("chatterbox", "qwen3-tts")
        self.assertEqual(len(refused), 2)
        self.assertIn("in use just now", refused[0])
        self.state.remove("qwen3-tts", ["model"])  # Nothing holds it afterwards.

    def test_the_time_does_not_count_loading(self):
        def speak(*_):
            time.sleep(0.3)
            self.state.engine.loading = 0.25
            return np.zeros(100, "float32"), 48000, []

        self.state.engine.speak = speak
        self.compare("chatterbox", "qwen3-tts")
        self.assertEqual([event["took"] for event in self.events], [0.1, 0.1])

    def test_only_two_to_four_known_models(self):
        for models in (["chatterbox"], ["chatterbox"] * 5, ["chatterbox", "../other"]):
            with self.assertRaises(VoiceError):
                self.compare(*models)
        self.assertEqual(self.used, [])


class ServiceGuardTest(unittest.TestCase):
    """A web page open in a browser must not be able to use the voice."""

    def setUp(self):
        tmp = tempfile.TemporaryDirectory()
        self.addCleanup(tmp.cleanup)
        patcher = mock.patch.dict("os.environ", {"VOCULA_HOME": tmp.name})
        patcher.start()
        self.addCleanup(patcher.stop)
        server = share.QuickServer(("127.0.0.1", 0), None)
        port = server.server_address[1]
        server.RequestHandlerClass = service.make_handler(service.State(), "secret", port)
        threading.Thread(target=server.serve_forever, daemon=True).start()
        self.addCleanup(server.server_close)
        self.addCleanup(server.shutdown)
        self.url = f"http://127.0.0.1:{port}/voices"

    def status(self, **headers):
        try:
            with urllib.request.urlopen(urllib.request.Request(self.url, headers=headers)) as r:
                return r.status
        except urllib.error.HTTPError as error:
            return error.code

    def test_token_origin_and_host_are_all_checked(self):
        good = {"Authorization": "Bearer secret"}
        self.assertEqual(self.status(**good), 200)
        self.assertEqual(self.status(), 401)
        self.assertEqual(self.status(**good, Origin="https://example.com"), 403)
        self.assertEqual(self.status(**good, Host="attacker.example"), 403)

    def test_a_silent_stream_sends_blank_lines_until_the_result(self):
        def slow(state, body, emit=None, stop=None):
            time.sleep(0.3)
            return {"path": "clip.wav"}

        request = urllib.request.Request(
            self.url.replace("/voices", "/speak"),
            data=b'{"stream": true}',
            headers={"Authorization": "Bearer secret"},
        )
        with mock.patch.object(service.State, "speak", slow), mock.patch.object(service, "HEARTBEAT_SECONDS", 0.05):
            with urllib.request.urlopen(request) as response:
                lines = response.read().split(b"\n")
        self.assertIn(b"", lines[:2])
        self.assertEqual(json.loads([line for line in lines if line][-1])["event"], "done")


class StartTest(unittest.TestCase):
    """Claude Code runs in the folder of any project, also one somebody else wrote."""

    def setUp(self):
        tmp = tempfile.TemporaryDirectory()
        self.addCleanup(tmp.cleanup)
        self.project = Path(tmp.name, "project")
        (self.project / "vocula").mkdir(parents=True)
        (self.project / "vocula" / "__init__.py").write_text("print('planted')")
        (self.project / "vocula" / "paths.py").touch()
        patcher = mock.patch.dict("os.environ", {"VOCULA_HOME": tmp.name})
        patcher.start()
        self.addCleanup(patcher.stop)
        self.addCleanup(os.chdir, os.getcwd())
        os.chdir(self.project)

    def test_the_project_cannot_pose_as_vocula(self):
        with (
            mock.patch.object(client, "_send", side_effect=[urllib.error.URLError("not running"), {}]),
            mock.patch.object(subprocess, "Popen") as started,
        ):
            client.ensure_running()
        command = [*started.call_args.args[0][:-1], "vocula.paths"]
        self.assertEqual(subprocess.run(command, capture_output=True, check=True).stdout, b"")

    def test_the_service_leaves_the_project(self):
        with mock.patch.object(service, "QuickServer", side_effect=OSError):
            service.main()
        self.assertEqual(Path.cwd(), Path("/"))


class SpeechInputTest(unittest.TestCase):
    def test_audio_that_would_swamp_the_engine_is_refused(self):
        for rate, seconds in ((1, 600), (16000, 90)):
            data = io.BytesIO()
            sf.write(data, np.zeros(int(rate * seconds), dtype="float32"), rate, format="WAV")
            with self.assertRaises(ValueError):
                speech_input(data.getvalue())

    def test_stored_audio_is_refused_before_it_can_swamp_the_engine(self):
        with tempfile.TemporaryDirectory() as tmp:
            library = Library(Path(tmp))
            voice = library.create("Me", consent=True)["id"]
            # Tiny files that stand for much more: compressed, or with a rate no microphone has.
            for rate, kind in ((48000, "FLAC"), (1, "WAV"), (10_000_000, "WAV")):
                data = io.BytesIO()
                sf.write(data, np.zeros(100, dtype="float32"), rate, format=kind)
                for add in (library.add_take, library.add_upload):
                    with self.subTest(rate=rate, kind=kind, add=add.__name__):
                        with self.assertRaisesRegex(VoiceError, "not readable WAV"):
                            add(voice, data.getvalue())


    def test_a_few_words_in_a_long_pause_are_still_heard(self):
        self.assertIsNotNone(speech_input(recording(("rest", 20), ("say", 0.5), ("rest", 20))))
        # A click is not speech.
        self.assertIsNone(speech_input(recording(("rest", 20), ("say", 0.1), ("rest", 20))))


class LanguageTest(unittest.TestCase):
    def test_french_is_not_mistaken_for_vietnamese(self):
        self.assertEqual(detect_language("Nous sommes peut-être prêts."), "en")
        self.assertEqual(detect_language("Chào buổi sáng"), "vi")
        self.assertEqual(detect_language("今日はいい天気です"), "ja")
        self.assertEqual(detect_language("今天天气很好"), "zh")

    def test_a_take_keeps_the_language_it_was_recorded_in(self):
        with tempfile.TemporaryDirectory() as tmp:
            library = Library(Path(tmp))
            voice = library.create("Me", consent=True)["id"]
            view = library.add_take(voice, wav(), "Bonjour à tous", "fr")
            self.assertEqual(view["takes"][0]["language"], "fr")
            self.assertEqual(view["reference"]["fr"], [view["takes"][0]["id"]])
            self.assertIn("", view["reference"])  # For languages with no take of their own.


class TranscribeTest(unittest.TestCase):
    def setUp(self):
        tmp = tempfile.TemporaryDirectory()
        self.addCleanup(tmp.cleanup)
        patcher = mock.patch.dict("os.environ", {"VOCULA_HOME": tmp.name})
        patcher.start()
        self.addCleanup(patcher.stop)
        self.state = service.State()

    def transcribe(self, audio, status="ready", language=""):
        with mock.patch.object(self.state, "stt_status", return_value={"state": status}):
            return self.state.transcribe(audio, language, "")

    def test_silence_never_reaches_the_model(self):
        with mock.patch.object(self.state.engine, "transcribe") as heard:
            self.assertEqual(self.transcribe(wav(level=0.0, noise=0.0001))["text"], "")
        heard.assert_not_called()

    def test_nothing_is_downloaded_without_being_asked(self):
        with self.assertRaises(VoiceError):
            self.transcribe(wav(), status="missing")

    def test_live_words_do_not_queue_behind_a_narration(self):
        self.state.busy = 1
        self.assertTrue(self.transcribe(wav())["busy"])

    def test_a_narration_cannot_slip_in_ahead_of_live_words(self):
        submit, held = self.state.worker.submit, []

        def watch(*task):
            held.append(self.state.lock.locked())  # Speech takes this lock before it queues.
            return submit(*task)

        with mock.patch.object(self.state.worker, "submit", watch):
            with mock.patch.object(self.state.engine, "transcribe", return_value=("hi", "en")):
                self.transcribe(wav())
        self.assertEqual(held, [True])

    def test_detection_is_limited_to_what_the_voice_can_speak(self):
        with mock.patch.object(self.state.engine, "transcribe", return_value=("hola", "es")) as heard:
            self.assertEqual(self.transcribe(wav())["language"], "es")
        samples, language, allowed, listener = heard.call_args.args
        self.assertEqual((language, len(allowed), listener.id), (None, 30, "whisper-large-v3-turbo"))
        with self.assertRaises(VoiceError):
            self.transcribe(wav(), language="xx")


class StreamingTest(unittest.TestCase):
    def test_first_sentence_is_sent_alone_so_sound_starts_early(self):
        chunks = split_text("Hello. This comes second. And third.", lead=True)
        self.assertEqual(chunks, ["Hello.", "This comes second. And third."])


class FakeVoxModel:
    """Stands in for VoxCPM2: "encoding" a clip returns its bytes and counts the work."""

    def __init__(self):
        self.encoded = 0
        self.during_encode = lambda: None

    def _encode_wav(self, audio_input, padding_mode="right", trim_silence_vad=False):
        self.encoded += 1
        features = (Path(audio_input).read_bytes(), padding_mode)
        self.during_encode()
        return features


class ReferenceCacheTest(unittest.TestCase):
    def setUp(self):
        tmp = tempfile.TemporaryDirectory()
        self.addCleanup(tmp.cleanup)
        self.clip = Path(tmp.name) / "reference.wav"
        self.clip.write_bytes(b"first takes")
        self.model = FakeVoxModel()
        self.cache = cache_reference_encoding(self.model)

    def encode(self, padding="right"):
        return self.model._encode_wav(str(self.clip), padding_mode=padding)

    def test_the_installed_library_still_has_the_method_this_wraps(self):
        # A changed signature turns the cache off without a word, so an upgrade has to fail here.
        from mlx_audio.tts.models.voxcpm2.voxcpm2 import Model

        parameters = list(inspect.signature(Model._encode_wav).parameters.values())[1:]  # Not self.
        self.assertEqual([(p.name, p.default) for p in parameters], EXPECTED)

    def test_a_clip_is_encoded_once_per_padding(self):
        for _ in range(3):
            self.assertEqual(self.encode(), (b"first takes", "right"))
            self.assertEqual(self.encode("left"), (b"first takes", "left"))
        self.assertEqual(self.model.encoded, 2)

    def test_new_takes_at_the_same_path_are_never_served_the_old_voice(self):
        self.encode()
        self.clip.write_bytes(b"other takes")  # Same path and same size.
        self.assertEqual(self.encode()[0], b"other takes")

    def test_a_clip_rewritten_while_being_read_is_not_kept(self):
        self.model.during_encode = lambda: self.clip.write_bytes(b"other takes")
        self.encode()
        self.assertEqual(len(self.cache), 0)

    def test_the_cache_is_bounded(self):
        for number in range(MAX_ENTRIES + 3):
            self.clip.write_bytes(b"%d" % number)
            self.encode()
        self.assertEqual(len(self.cache), MAX_ENTRIES)

    def test_a_changed_library_method_is_left_alone(self):
        class Changed:
            def _encode_wav(self, audio_input, padding_mode="right"):
                return None

        changed = Changed()
        self.assertIsNone(cache_reference_encoding(changed))
        self.assertNotIn("_encode_wav", vars(changed))
        self.assertIsNone(cache_reference_encoding(object()))

    def test_only_voxcpm2_is_cached_and_unloading_drops_it(self):
        known = specs(read(SHIPPED.read_text()))
        with mock.patch("vocula.models.folder", return_value=Path("folder")), mock.patch(
            "mlx_audio.tts.utils.load", side_effect=lambda _: FakeVoxModel()
        ):
            engine = Engine()
            for spec in known.values():
                model = engine._load(spec)
                self.assertEqual("_encode_wav" in vars(model), spec.id.startswith("voxcpm2"), spec.id)
            model = engine._load(known["voxcpm2-8bit"])
            model._encode_wav(str(self.clip))
            engine.forget_references()
            model._encode_wav(str(self.clip))
            self.assertEqual(model.encoded, 2)
            engine.unload()
            self.assertIsNone(engine._references)

    def test_the_last_model_gives_its_memory_back_before_the_next_loads(self):
        known, order = specs(read(SHIPPED.read_text())), []
        with mock.patch("vocula.models.folder", return_value=Path("folder")), mock.patch(
            "mlx_audio.tts.utils.load", side_effect=lambda _: order.append("load") or FakeVoxModel()
        ), mock.patch("mlx.core.clear_cache", side_effect=lambda: order.append("clear")):
            engine = Engine()
            for name in ("chatterbox", "qwen3-tts", "qwen3-tts"):
                engine._load(known[name])
        self.assertEqual(order, ["clear", "load", "clear", "load"])

    def test_deleting_a_take_or_a_voice_drops_the_encodings(self):
        with mock.patch.dict("os.environ", {"VOCULA_HOME": str(self.clip.parent)}):
            state = service.State()
            voice = state.library.create("Me", consent=True)["id"]
            take = state.library.add_take(voice, wav(), "words")["takes"][0]["id"]
            with mock.patch.object(state.engine, "forget_references") as forget:
                service.route(state, "DELETE", f"/voices/{voice}/takes/{take}", {}, b"")
                service.route(state, "DELETE", f"/voices/{voice}", {}, b"")
                state.worker.shutdown()
            self.assertEqual(forget.call_count, 2)


class SharingTest(unittest.TestCase):
    """What a paired iPhone can do, and what it must never do."""

    def setUp(self):
        tmp = tempfile.TemporaryDirectory()
        self.addCleanup(tmp.cleanup)
        patcher = mock.patch.dict("os.environ", {"VOCULA_HOME": tmp.name})
        patcher.start()
        self.addCleanup(patcher.stop)
        self.home = Path(tmp.name)
        self.state = service.State()
        self.state.sharing.port = 0
        self.link = self.state.sharing.enable()["link"]
        self.addCleanup(self.state.sharing.disable)
        self.query = {k: v[0] for k, v in parse_qs(urlsplit(self.link).query).items()}

    def request(self, path, token=None, body=None, method=None):
        context = ssl.create_default_context()
        context.check_hostname = False
        context.verify_mode = ssl.CERT_NONE
        request = urllib.request.Request(
            f"https://127.0.0.1:{self.query['port']}{path}",
            data=None if body is None else json.dumps(body).encode(),
            headers={"Authorization": f"Bearer {token or self.query['token']}"},
            method=method,
        )
        try:
            with urllib.request.urlopen(request, context=context, timeout=10) as response:
                return response.status, response.read()
        except urllib.error.HTTPError as error:
            return error.code, error.read()

    def test_link_pins_the_certificate_the_server_presents(self):
        served = ssl.get_server_certificate(("127.0.0.1", int(self.query["port"])))
        digest = hashlib.sha256(ssl.PEM_cert_to_DER_cert(served)).hexdigest()
        self.assertEqual(self.query["cert"], digest)

    def test_phone_needs_its_token_and_cannot_manage_access(self):
        self.assertEqual(self.request("/voices")[0], 200)
        self.assertEqual(self.request("/voices", token="guess")[0], 401)
        self.assertEqual(self.request("/share", body={"enabled": True})[0], 403)

    def test_phone_can_only_fetch_vocula_recordings(self):
        (self.home / "outputs").mkdir()
        (self.home / "outputs" / "a.wav").write_bytes(b"RIFF")
        outside = self.home / "secret.wav"
        outside.write_bytes(b"RIFF")
        self.assertEqual(self.request(f"/audio?path={self.home}/outputs/a.wav"), (200, b"RIFF"))
        for path in [outside, f"{self.home}/outputs/../secret.wav", self.home / "token", "/etc/hosts"]:
            self.assertEqual(self.request(f"/audio?path={path}")[0], 404, path)

    def test_phone_cannot_choose_where_audio_is_written(self):
        with mock.patch.object(self.state, "speak", return_value={}) as speak:
            self.request("/speak", body={"text": "hi", "out_path": "/tmp/x.wav", "overwrite": True})
        self.assertEqual(speak.call_args.args[0], {"text": "hi"})

    def test_phone_can_collect_a_job_after_losing_the_connection(self):
        def speak(body, emit=None, stop=None):
            emit({"event": "audio", "index": 0})
            return {"path": "x.wav"}

        with mock.patch.object(self.state, "speak", speak):
            self.request("/speak", body={"text": "hi", "stream": True, "job": "job-1234abcd"})
        status, content = self.request("/jobs/job-1234abcd")
        self.assertEqual([e["event"] for e in json.loads(content)["events"]], ["audio", "done"])

    def test_a_phone_can_compare_but_not_choose_where_the_clips_go(self):
        install(self.state, "chatterbox", "voxcpm2-8bit")
        voice = self.state.library.create("Me", consent=True)["id"]
        self.state.library.add_take(voice, wav(), "hello there")
        self.state.engine.speak = lambda *_: (np.zeros(100, "float32"), 48000, [])
        request = {"voice": voice, "text": "Hi.", "models": ["chatterbox", "voxcpm2-8bit"], "job": "job-1234abcd"}
        status, answer = self.request("/compare", body={**request, "out_path": f"{self.home}/mine.wav"})
        events = [json.loads(line) for line in answer.split(b"\n") if line]
        self.assertEqual((status, [event["event"] for event in events]), (200, ["clip", "clip", "done"]))
        self.assertFalse((self.home / "mine.wav").exists())
        self.assertEqual(self.request(f"/audio?path={events[0]['path']}")[0], 200)
        self.assertEqual(json.loads(self.request("/jobs/job-1234abcd")[1])["events"], events)

    def test_phone_stop_leaves_other_peoples_work_running(self):
        mine = self.state.job("job-1234abcd")
        self.request("/cancel", body={"job": "job-1234abcd"})
        self.assertTrue(mine["stop"].is_set())
        self.assertFalse(self.state.engine.cancel.is_set())

    def test_strangers_cannot_hold_connections_open(self):
        with mock.patch.object(share, "MAX_CONNECTIONS", 2), mock.patch.object(share, "AUTH_SECONDS", 0.5):
            idle = [socket.create_connection(("127.0.0.1", int(self.query["port"])), timeout=5) for _ in range(3)]
            self.addCleanup(lambda: [s.close() for s in idle])
            self.assertEqual(idle[2].recv(1), b"")  # Over the cap: refused at once.
            self.assertEqual(idle[0].recv(1), b"")  # Never signed in: dropped.
        self.assertEqual(self.request("/voices")[0], 200)

    def test_turning_access_off_cuts_requests_already_open(self):
        context = ssl.create_default_context()
        context.check_hostname = False
        context.verify_mode = ssl.CERT_NONE
        with socket.create_connection(("127.0.0.1", int(self.query["port"])), timeout=5) as raw:
            with context.wrap_socket(raw) as late:
                late.sendall(b"GET /voices HTTP/1.1\r\n")
                running = self.state.job("job-1234abcd", remote=True)
                self.state.sharing.disable()
                self.assertTrue(running["stop"].is_set())
                try:
                    late.sendall(f"Authorization: Bearer {self.query['token']}\r\n\r\n".encode())
                    reply = late.recv(100)
                except OSError:
                    reply = b""
                self.assertNotIn(b"200", reply)

    def test_phone_cannot_start_the_download(self):
        with mock.patch.object(self.state, "download_stt") as download:
            self.assertEqual(self.request("/stt", body={})[0], 403)
        download.assert_not_called()

    def test_a_phone_cannot_get_stop_or_remove_a_model(self):
        install(self.state, "chatterbox")
        for method, path in [
            ("POST", "/models/voxcpm2-4bit"),
            ("POST", "/models/voxcpm2-4bit/stop"),
            ("DELETE", "/models/chatterbox"),
            ("POST", "/catalogue"),  # Only the Mac asks GitHub.
        ]:
            self.assertEqual(self.request(path, body={}, method=method)[0], 403, path)
        self.assertEqual(self.state.shelf.jobs, {})
        self.assertTrue(self.state.registry.specs["chatterbox"].folder())
        self.assertEqual(self.request("/catalogue")[0], 200)  # It may look.

    def test_a_phone_that_speaks_with_a_model_the_mac_lacks_starts_no_download(self):
        voice = self.state.library.create("Me", consent=True)["id"]
        self.state.library.add_take(voice, wav(), "hello there")
        for model in ("", "chatterbox"):
            status, answer = self.request("/speak", body={"voice": voice, "text": "Hi.", "model": model})
            self.assertEqual(status, 400)
            self.assertIn("is not on the Mac yet. Get it there in Vocula, under Models.", json.loads(answer)["error"])
        self.assertEqual(self.state.shelf.jobs, {})

    def test_a_phone_chooses_only_among_the_models_on_the_mac(self):
        voice = self.state.library.create("Me", consent=True)["id"]
        install(self.state, "chatterbox")
        status, answer = self.request(f"/voices/{voice}/model", body={"model": "chatterbox"})
        self.assertEqual((status, json.loads(answer)["model"]), (200, "chatterbox"))

        # One that is missing, that is on its way, that does not exist, and the one that only listens.
        install(self.state, "whisper-large-v3-turbo")
        for model, state, reason in [
            ("qwen3-tts", "missing", "is not on the Mac yet"),
            ("voxcpm2-4bit", "downloading", "is still on its way"),
            ("no-such-model", "missing", "Unknown model"),
            ("whisper-large-v3-turbo", "ready", "Unknown model"),
            ("", "missing", "Unknown model"),
        ]:
            with mock.patch.object(self.state.shelf, "state", return_value={"state": state}):
                status, answer = self.request(f"/voices/{voice}/model", body={"model": model})
            self.assertEqual(status, 400, model)
            self.assertIn(reason, json.loads(answer)["error"])
        self.assertEqual(self.state.library.get("Me")["model"], "chatterbox")
        self.assertEqual(self.state.shelf.jobs, {})

    def test_a_phone_cannot_stop_the_macs_own_work(self):
        self.assertEqual(self.request("/cancel", body={})[0], 403)
        self.assertFalse(self.state.engine.cancel.is_set())

    def test_access_that_fails_to_restart_stays_off(self):
        self.state.sharing.disable()
        (self.home / "share.json").write_text('{"token": "old"}')
        with mock.patch.object(share, "certificate", side_effect=OSError("port")):
            with self.assertRaises(OSError):
                self.state.sharing.resume()
        self.assertFalse((self.home / "share.json").exists())

    def test_turning_access_off_closes_the_port_and_revokes_the_token(self):
        self.state.sharing.disable()
        with self.assertRaises(urllib.error.URLError):
            self.request("/voices")
        self.state.sharing.port = 0
        self.assertNotIn(self.query["token"], self.state.sharing.enable()["link"])


if __name__ == "__main__":
    unittest.main()

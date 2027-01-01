import io
import tempfile
import threading
import unittest
import urllib.error
import urllib.request
from http.server import ThreadingHTTPServer
from pathlib import Path
from unittest import mock

import numpy as np
import soundfile as sf

from vong import service
from vong.models import split_text
from vong.voices import Library, VoiceError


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

    def test_partial_transcript_is_dropped(self):
        self.library.add_take(self.voice, wav(), "has words")
        self.library.add_take(self.voice, wav(), "")
        _, transcript = self.library.reference(self.voice, "en", Path(self.tmp.name))
        self.assertIsNone(transcript)

    def test_ids_cannot_escape_the_library(self):
        with self.assertRaises(VoiceError):
            self.library.delete("../..")


class TextTest(unittest.TestCase):
    def test_long_scripts_split_at_sentences_and_lose_nothing(self):
        text = "This is a sentence. " * 40
        chunks = split_text(text)
        self.assertTrue(all(len(c) <= 220 and c.endswith(".") for c in chunks))
        self.assertEqual(" ".join(chunks), text.strip())


class ServiceGuardTest(unittest.TestCase):
    """A web page open in a browser must not be able to use the voice."""

    def setUp(self):
        tmp = tempfile.TemporaryDirectory()
        self.addCleanup(tmp.cleanup)
        patcher = mock.patch.dict("os.environ", {"VONG_HOME": tmp.name})
        patcher.start()
        self.addCleanup(patcher.stop)
        server = ThreadingHTTPServer(("127.0.0.1", 0), None)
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



class StreamingTest(unittest.TestCase):
    def test_first_sentence_is_sent_alone_so_sound_starts_early(self):
        chunks = split_text("Hello. This comes second. And third.", lead=True)
        self.assertEqual(chunks, ["Hello.", "This comes second. And third."])


if __name__ == "__main__":
    unittest.main()

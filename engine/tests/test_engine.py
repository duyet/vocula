import hashlib
import io
import json
import socket
import ssl
import tempfile
import threading
import time
import unittest
import urllib.error
import urllib.request
from pathlib import Path
from unittest import mock
from urllib.parse import parse_qs, urlsplit

import numpy as np
import soundfile as sf

from vocula import share, service
from vocula.models import split_text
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


    def test_a_retried_upload_is_kept_once(self):
        self.library.add_take(self.voice, wav(), "hello")
        self.library.add_take(self.voice, wav(seconds=6), "again")
        view = self.library.add_take(self.voice, wav(), "hello")
        self.assertEqual([t["transcript"] for t in view["takes"]], ["again", "hello"])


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



class StreamingTest(unittest.TestCase):
    def test_first_sentence_is_sent_alone_so_sound_starts_early(self):
        chunks = split_text("Hello. This comes second. And third.", lead=True)
        self.assertEqual(chunks, ["Hello.", "This comes second. And third."])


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

    def request(self, path, token=None, body=None):
        context = ssl.create_default_context()
        context.check_hostname = False
        context.verify_mode = ssl.CERT_NONE
        request = urllib.request.Request(
            f"https://127.0.0.1:{self.query['port']}{path}",
            data=None if body is None else json.dumps(body).encode(),
            headers={"Authorization": f"Bearer {token or self.query['token']}"},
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

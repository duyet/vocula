import dataclasses
import json
import threading
import time
import unittest
from unittest import mock

import numpy as np
from test_engine import wav
from test_registry import CONFIG, NEW, OLD, WEIGHTS, ServerTest, listed, part, weights

from vocula import downloads, service, shelf
from vocula.downloads import Part, fetch, folder
from vocula.models import DEFAULT_MODEL, STT_MODEL
from vocula.voices import VoiceError

SECOND = "mlx-community/Second"


class ShelfTest(ServerTest):
    """Getting and removing models, with two small ones in place of the real ones."""

    def setUp(self):
        super().setUp()
        self.state = service.State()
        self.shelf = self.state.shelf
        self.addCleanup(self.shelf.worker.shutdown)
        self.addCleanup(self.go_on.set)
        memory = mock.patch.object(shelf, "memory_gb", return_value=16)
        memory.start()
        self.addCleanup(memory.stop)
        known = self.state.registry.specs
        known[DEFAULT_MODEL] = dataclasses.replace(known[DEFAULT_MODEL], parts=(part(),))
        known["chatterbox"] = dataclasses.replace(known["chatterbox"], parts=(part(repo=SECOND),))
        known[STT_MODEL] = dataclasses.replace(known[STT_MODEL], parts=(part(repo="mlx-community/Third"),))
        for repo in ("mlx-community/Model", SECOND, "mlx-community/Third"):
            for revision in (OLD, NEW):
                self.files[f"/{repo}/resolve/{revision}/config.json"] = CONFIG
                self.files[f"/{repo}/resolve/{revision}/model.safetensors"] = weights(revision)

    def ask(self, method, path, **query):
        return service.route(self.state, method, path, {key: [value] for key, value in query.items()}, b"")

    def build(self, name=DEFAULT_MODEL):
        builds = [build for model in self.ask("GET", "/catalogue")["models"] for build in model["builds"]]
        return next(build for build in builds if build["id"] == name)

    def rows(self):
        return {(row["model"], row["kind"]): row for row in self.ask("GET", "/catalogue")["downloads"]}

    def wait(self, for_what):
        until = time.monotonic() + 10
        while not for_what():
            self.assertLess(time.monotonic(), until, "It took too long.")
            threading.Event().wait(0.01)  # `time.sleep` is switched off here.

    def finish(self, name=DEFAULT_MODEL):
        self.shelf.jobs[name].work.result(10)

    def on_disk(self):
        """What the files of this Mac take, each counted once."""
        files = [path.stat() for place in (downloads.root(), self.shared) for path in place.glob("*/*/*/*") if path.is_file()]
        return sum({file.st_ino: file.st_size for file in files}.values())

    def share(self, name=DEFAULT_MODEL):
        """Another program has the same model."""
        for one in self.state.registry.specs[name].parts:
            for file, content in zip(one.files, (CONFIG, WEIGHTS)):
                blob = self.shared / one.name / "blobs" / file.sha256
                link = self.shared / one.name / "snapshots" / NEW / file.path
                for path in (blob, link):
                    path.parent.mkdir(parents=True, exist_ok=True)
                blob.write_bytes(content)
                link.symlink_to(blob)
        return blob

    # Getting

    def test_a_model_is_fetched_when_asked_and_a_second_waits(self):
        self.hold = 1_000_000
        self.assertEqual(self.build()["state"], "missing")
        self.ask("POST", f"/models/{DEFAULT_MODEL}")
        self.ask("POST", "/models/chatterbox")
        self.wait(lambda: self.build()["done"] >= 1_000_000)
        self.assertEqual((self.build()["state"], self.build("chatterbox")["state"]), ("downloading", "waiting"))
        self.assertFalse([path for path in self.paths() if SECOND in path])
        self.ask("POST", f"/models/{DEFAULT_MODEL}")  # Pressed twice, fetched once.
        self.go_on.set()
        self.finish("chatterbox")
        for name in (DEFAULT_MODEL, "chatterbox"):
            self.assertEqual((self.build(name)["state"], self.build(name)["installed"]), ("ready", True))
        self.assertEqual(len(self.asked), 4)

    def test_a_stopped_download_keeps_what_arrived_and_goes_on(self):
        self.hold = 1_000_000  # More than one chunk is left then.
        self.ask("POST", f"/models/{DEFAULT_MODEL}")
        self.wait(lambda: self.build()["done"] >= 1_000_000)
        self.ask("POST", f"/models/{DEFAULT_MODEL}/stop")
        self.assertEqual(self.build()["state"], "stopped")  # At once, whatever the network does.
        self.go_on.set()
        self.finish()
        self.assertGreaterEqual(self.build()["done"], 1_000_000)
        kept = self.build()["done"]
        self.assertLess(kept, part().size)
        self.asked.clear()
        self.ask("POST", f"/models/{DEFAULT_MODEL}")
        self.finish()
        self.assertEqual(self.build()["state"], "ready")
        self.assertEqual(self.asked[0][1]["Range"], f"bytes={kept - len(CONFIG)}-")

    def test_a_stop_is_heard_while_the_connection_is_lost(self):
        self.breaks_after = [0] * downloads.TRIES
        with mock.patch.object(downloads.time, "sleep", lambda _: self.shelf.stop(DEFAULT_MODEL)):
            self.ask("POST", f"/models/{DEFAULT_MODEL}")
            self.finish()
        self.assertEqual(len(self.asked), 2)
        self.assertEqual((self.build()["state"], self.build()["error"]), ("stopped", None))

    def test_one_that_waits_can_be_stopped_before_it_asks_anybody(self):
        self.hold = 1_000_000
        self.ask("POST", f"/models/{DEFAULT_MODEL}")
        self.ask("POST", "/models/chatterbox")
        self.ask("POST", "/models/chatterbox/stop")
        self.assertEqual(self.build("chatterbox")["state"], "missing")
        self.go_on.set()
        self.finish("chatterbox")
        self.assertFalse([path for path in self.paths() if SECOND in path])

    def test_too_little_space_is_said_before_the_first_byte(self):
        size = part().size
        for free, lack in ((size + shelf.SPARE_BYTES - 1, True), (size + shelf.SPARE_BYTES, False)):
            with mock.patch.object(downloads, "free", return_value=free):
                self.assertEqual(bool(self.build()["lack"]), lack)
                if lack:
                    with self.assertRaisesRegex(VoiceError, "Needs 0.0 GB and 1 GB to spare, and 1.0 GB is free"):
                        self.ask("POST", f"/models/{DEFAULT_MODEL}")
                    self.assertEqual(self.asked, [])
                else:
                    self.ask("POST", f"/models/{DEFAULT_MODEL}")
                    self.finish()
        self.assertTrue(self.build()["installed"])

    def test_space_that_went_while_it_waited_is_noticed(self):
        self.hold = 1_000_000
        self.ask("POST", f"/models/{DEFAULT_MODEL}")
        self.ask("POST", "/models/chatterbox")
        with mock.patch.object(downloads, "free", return_value=5):
            self.go_on.set()
            self.finish("chatterbox")
            self.assertEqual(self.build("chatterbox")["state"], "failed")
        self.assertIn("is free", self.build("chatterbox")["error"])
        self.assertFalse([path for path in self.paths() if SECOND in path])

    def test_what_is_here_already_needs_no_space(self):
        self.assertEqual(downloads.left([part()]), part().size)
        self.share()
        self.assertEqual(downloads.left([part()]), len(CONFIG))  # The large file becomes a link.
        for link in self.shared.glob("*/snapshots/*/model.safetensors"):
            link.unlink()
            link.write_bytes(weights(OLD))
        self.assertEqual(downloads.left([part()]), part().size)  # As large, but another file.

    def test_a_model_for_a_larger_mac_is_not_fetched(self):
        with mock.patch.object(shelf, "memory_gb", return_value=8):
            self.assertEqual(self.build()["lack"]["what"], "memory")
            with self.assertRaisesRegex(VoiceError, "Needs a Mac with 16 GB of memory. This one has 8 GB."):
                self.ask("POST", f"/models/{DEFAULT_MODEL}")
            self.assertIsNone(self.build("chatterbox")["lack"])  # Nobody has measured it.
            fetch((part(OLD),))
            self.assertIsNone(self.build()["lack"])  # It is here, so it may go on.

    def test_a_failure_says_why_and_can_be_tried_again(self):
        gone = self.files.pop(f"/mlx-community/Model/resolve/{NEW}/model.safetensors")
        self.ask("POST", f"/models/{DEFAULT_MODEL}")
        self.finish()
        self.assertEqual(self.build()["state"], "failed")
        self.assertIn("error 404", self.build()["error"])
        self.files[f"/mlx-community/Model/resolve/{NEW}/model.safetensors"] = gone
        self.ask("POST", f"/models/{DEFAULT_MODEL}")
        self.finish()
        self.assertEqual((self.build()["state"], self.build()["error"]), ("ready", None))

    def test_an_older_version_speaks_until_the_person_updates(self):
        fetch((part(OLD),))
        spec = self.state.registry.specs[DEFAULT_MODEL]
        view = self.build()
        self.assertEqual((view["state"], view["installed"], view["newest"]), ("ready", True, False))
        self.assertEqual(view["left"], part().size)  # The sizes are the same, the files are not.
        with mock.patch("mlx_audio.tts.utils.load", side_effect=lambda path: path) as load:
            with mock.patch("vocula.models.cache_reference_encoding"):
                self.assertIn(OLD, self.state.engine._load(spec))
                self.ask("POST", f"/models/{DEFAULT_MODEL}")
                self.finish()
                self.assertTrue(self.build()["newest"])
                self.assertIn(NEW, self.state.engine._load(spec))  # Not the one still in memory.
                self.state.engine._load(spec)
        self.assertEqual(load.call_count, 2)
        self.assertEqual(set(self.rows()), {(DEFAULT_MODEL, "model"), (DEFAULT_MODEL, "old")})

    def test_an_update_fetches_only_what_changed(self):
        changed = b'{"model_type": "voxcpm3"}'
        known = Part("mlx-community/Model", OLD, (listed("config.json", changed), listed("model.safetensors", WEIGHTS)))
        self.files[f"/mlx-community/Model/resolve/{OLD}/config.json"] = changed
        self.files[f"/mlx-community/Model/resolve/{OLD}/model.safetensors"] = WEIGHTS
        fetch((known,))
        self.asked.clear()
        self.assertEqual(self.build()["left"], len(CONFIG))
        self.ask("POST", f"/models/{DEFAULT_MODEL}")
        self.finish()
        self.assertEqual(self.paths(), [f"/mlx-community/Model/resolve/{NEW}/config.json"])
        rows = self.rows()
        # Both versions have the large file, and no other program does.
        self.assertEqual((rows[DEFAULT_MODEL, "old"]["frees"], rows[DEFAULT_MODEL, "old"]["shared"]), (len(changed), False))

    def test_the_speech_model_uses_the_same_queue(self):
        self.hold = 1_000_000
        self.ask("POST", f"/models/{DEFAULT_MODEL}")
        self.assertEqual(self.ask("POST", "/stt")["state"], "downloading")
        self.go_on.set()
        self.finish(STT_MODEL)
        self.assertEqual(self.ask("GET", "/stt")["state"], "ready")
        self.assertTrue(self.rows()[STT_MODEL, "model"]["listens"])

    # Removing

    def test_the_space_it_reports_is_what_the_disk_gets_back(self):
        fetch((part(OLD),))
        fetch((part(),))
        fetch((part(repo=SECOND),))
        for name, kind in ((DEFAULT_MODEL, "old"), (DEFAULT_MODEL, "model"), ("chatterbox", "model")):
            before, promised = self.on_disk(), self.rows()[name, kind]["frees"]
            freed = self.ask("DELETE", f"/models/{name}", kind=kind)
            self.assertEqual(freed, {"freed": before - self.on_disk(), "error": None})
            self.assertEqual(freed["freed"], promised)
            self.assertGreater(promised, len(WEIGHTS))
        self.assertEqual((self.on_disk(), self.rows()), (0, {}))
        self.assertFalse(list(downloads.root().glob("*/snapshots/*")))
        self.assertEqual(self.build()["state"], "missing")

    def test_a_file_of_another_program_stays_and_is_not_counted(self):
        theirs = self.share()
        fetch((part(),))
        row = self.rows()[DEFAULT_MODEL, "model"]
        self.assertEqual((row["bytes"], row["frees"], row["shared"]), (part().size, len(CONFIG), True))
        self.assertEqual(self.ask("DELETE", f"/models/{DEFAULT_MODEL}")["freed"], len(CONFIG))
        self.assertEqual(theirs.read_bytes(), WEIGHTS)
        self.assertIsNone(folder(part()))

    def test_nothing_behind_a_link_is_removed(self):
        theirs = self.home / "theirs"
        theirs.mkdir()
        (theirs / "model.safetensors").write_bytes(WEIGHTS)
        snapshots = downloads.root() / part().name / "snapshots"
        snapshots.mkdir(parents=True)
        (snapshots / OLD).symlink_to(theirs)
        self.assertEqual(self.ask("DELETE", f"/models/{DEFAULT_MODEL}")["freed"], 0)
        self.assertTrue((theirs / "model.safetensors").exists())

    def test_a_part_that_another_model_needs_stays(self):
        both = (part(), part(repo=SECOND))
        known = self.state.registry.specs
        known["chatterbox"] = dataclasses.replace(known["chatterbox"], parts=both)
        fetch(both)
        self.ask("DELETE", "/models/chatterbox")
        self.assertFalse(known["chatterbox"].folder())
        self.assertTrue(known[DEFAULT_MODEL].folder())

    def test_an_unfinished_download_can_be_removed(self):
        self.breaks_after = [len(CONFIG), 1_200_000] + [0] * downloads.TRIES
        self.ask("POST", f"/models/{DEFAULT_MODEL}")
        with self.assertRaisesRegex(VoiceError, "Stop that first"):
            self.hold, self.breaks_after = 1_000_000, []
            self.ask("POST", "/models/chatterbox")
            self.ask("DELETE", "/models/chatterbox")
        self.go_on.set()
        self.finish("chatterbox")
        self.ask("DELETE", "/models/chatterbox")
        fetch((part(OLD),))
        self.ask("DELETE", f"/models/{DEFAULT_MODEL}", kind="unfinished")
        self.assertEqual(folder(part()).name, OLD)  # The version in use is not part of it.

    def test_a_removal_that_fails_says_so_and_counts_only_what_is_gone(self):
        fetch((part(),))
        unlink = downloads.Path.unlink

        def refuse(path, missing_ok=False):
            if path.suffix == ".safetensors":
                raise PermissionError(1, "Operation not permitted")
            unlink(path, missing_ok)

        with mock.patch.object(downloads.Path, "unlink", refuse):
            result = self.ask("DELETE", f"/models/{DEFAULT_MODEL}")
        self.assertIn("Operation not permitted", result["error"])
        self.assertIn(result["freed"], (0, len(CONFIG)))  # Files have no order.
        self.assertGreaterEqual(sum(row["bytes"] for row in self.rows().values()), len(WEIGHTS))

    def test_a_model_that_cannot_be_removed_goes_on(self):
        fetch((part(),))
        with mock.patch.object(downloads.Path, "unlink", side_effect=PermissionError(1, "Operation not permitted")):
            self.assertEqual(self.ask("DELETE", f"/models/{DEFAULT_MODEL}")["freed"], 0)
        self.assertTrue(self.build()["installed"])

    # Voices

    def speak(self, voice, model=""):
        return self.state.speak({"voice": voice, "text": "Hi.", "model": model})

    def voice(self, model=""):
        voice = self.state.library.create(f"Voice {model}", consent=True)["id"]
        self.state.library.add_take(voice, wav(), "hello there")
        if model:
            self.state.set_model(voice, model)
        return voice

    def test_a_model_stays_while_a_clip_is_made_with_it(self):
        fetch((part(),))
        voice, began, end = self.voice(), threading.Event(), threading.Event()

        def work(*_):
            began.set()
            end.wait(10)
            return np.zeros(100, "float32"), 48000, []

        self.state.engine.speak = work
        talk = threading.Thread(target=self.speak, args=(voice,))
        talk.start()
        began.wait(10)
        with self.assertRaisesRegex(VoiceError, "in use just now"):
            self.ask("DELETE", f"/models/{DEFAULT_MODEL}")
        self.assertTrue(folder(part()))
        end.set()
        talk.join()
        self.assertTrue(self.rows()[DEFAULT_MODEL, "model"]["used"])
        self.ask("DELETE", f"/models/{DEFAULT_MODEL}")
        self.assertIsNone(folder(part()))

    def test_voices_go_on_with_another_model_that_is_here(self):
        fetch((part(),))
        fetch((part(repo=SECOND),))
        plain, chosen = self.voice(), self.voice("chatterbox")

        def models():
            return [self.state.library.get(voice)["model"] for voice in (plain, chosen)]

        self.ask("DELETE", "/models/chatterbox", kind="old")
        self.assertEqual(models(), [None, "chatterbox"])
        self.ask("DELETE", "/models/chatterbox")
        self.assertEqual(models(), [None, DEFAULT_MODEL])
        fetch((part(repo=SECOND),))
        self.ask("DELETE", f"/models/{DEFAULT_MODEL}")
        self.assertEqual(models(), ["chatterbox", "chatterbox"])
        self.ask("DELETE", "/models/chatterbox")  # The last one: nothing could speak instead.
        self.assertEqual(models(), ["chatterbox", "chatterbox"])
        fetch((part(),))
        self.ask("DELETE", "/models/chatterbox", kind="unfinished")
        self.assertEqual(models(), ["chatterbox", "chatterbox"])  # It was not here, so nothing changed.

    def test_the_default_follows_before_any_other(self):
        known = self.state.registry.specs
        third = dataclasses.replace(known["qwen3-tts"], parts=(part(repo="mlx-community/Third"),))
        # The default is the last in the list.
        known["qwen3-tts"], known[DEFAULT_MODEL] = third, known.pop(DEFAULT_MODEL)
        for name in ("qwen3-tts", "chatterbox", DEFAULT_MODEL):
            fetch(known[name].parts)
        voice = self.voice("chatterbox")
        self.ask("DELETE", "/models/chatterbox")
        self.assertEqual(self.state.library.get(voice)["model"], DEFAULT_MODEL)

    def test_a_removed_model_leaves_the_memory_too(self):
        fetch((part(),))
        self.state.engine.loaded, self.state.engine._model = DEFAULT_MODEL, object()
        self.ask("DELETE", f"/models/{DEFAULT_MODEL}")
        self.state.worker.submit(lambda: None).result()
        self.assertFalse(self.state.engine.holding)

    def test_the_apps_learn_which_models_need_the_words(self):
        builds = [build for model in self.ask("GET", "/catalogue")["models"] for build in model["builds"]]
        self.assertEqual([build["id"] for build in builds if build["words"]], ["qwen3-tts"])

    def test_the_pace_on_this_mac_comes_from_clips_long_enough_to_tell(self):
        fetch((part(),))
        voice, now = self.voice(), [0.0]
        seconds = 2

        def work(*_):
            now[0] += 15
            return np.zeros(seconds * 1000, "float32"), 1000, []

        self.state.engine.speak = work
        with mock.patch.object(service.time, "monotonic", lambda: now[0]):
            self.speak(voice)
            self.state.engine.loaded = DEFAULT_MODEL
            self.speak(voice)
            self.assertIsNone(self.build()["pace"])  # Too short a clip.
            seconds = 10
            self.state.engine.loaded = None
            self.speak(voice)
            self.assertIsNone(self.build()["pace"])  # Loading the model took some of the time.
            self.state.engine.loaded = DEFAULT_MODEL
            self.speak(voice)
            self.assertEqual(self.build()["pace"], 1.5)

    # The list

    def test_what_needs_a_newer_vocula_is_shown_with_the_reason(self):
        listed_ = next(model for model in self.state.registry.data["models"] if model["id"] == "chatterbox")
        del self.state.registry.specs["chatterbox"]
        for version, text in (("99.0.0", "Needs Vocula 99.0.0 or newer."), ("0.1.0", "Needs a newer Vocula.")):
            listed_["builds"][0]["needs_vocula"] = version
            self.assertEqual(self.build("chatterbox")["lack"], {"what": "vocula", "text": text})
        with self.assertRaisesRegex(VoiceError, "does not know that model"):
            self.ask("POST", "/models/chatterbox")
        self.assertNotIn("chatterbox", [view["id"] for view in self.ask("GET", "/models")])

    def test_the_list_says_which_app_is_the_newest(self):
        self.state.registry.data["app"] = {"mac": {"version": "0.2.1"}}
        self.assertEqual(self.ask("GET", "/catalogue")["app"], {"mac": {"version": "0.2.1"}})

    def test_a_withdrawn_model_shows_only_where_it_is(self):
        known = self.state.registry
        model = next(model for model in known.data["models"] if model["id"] == "chatterbox")
        model.update(status="withdrawn", withdrawn={"date": "2027-01-02", "reason": "Its licence changed."})
        known.specs["chatterbox"] = dataclasses.replace(known.specs["chatterbox"], offered=False)
        self.assertNotIn("chatterbox", [model["id"] for model in self.ask("GET", "/catalogue")["models"]])
        with self.assertRaisesRegex(VoiceError, "no longer offered"):
            self.ask("POST", "/models/chatterbox")
        fetch((part(repo=SECOND),))
        self.assertTrue(self.build("chatterbox")["installed"])

    def test_opening_models_asks_for_a_newer_list_once_an_hour(self):
        self.files["/v1.json"] = json.dumps(self.state.registry.data | {"serial": 999}).encode()
        now = time.time()
        for minutes, asked in ((0, 1), (59, 1), (61, 2)):
            with mock.patch.object(service.time, "time", return_value=now + minutes * 60):
                self.ask("GET", "/catalogue")
                self.ask("POST", "/catalogue")
            self.assertEqual(len(self.asked), asked)
        self.assertEqual(self.state.registry.serial, 999)


if __name__ == "__main__":
    unittest.main()

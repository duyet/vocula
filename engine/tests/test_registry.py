import copy
import dataclasses
import errno
import hashlib
import json
import os
import shutil
import subprocess
import sys
import tempfile
import threading
import unittest
from http.server import BaseHTTPRequestHandler, ThreadingHTTPServer
from pathlib import Path
from unittest import mock

from vocula import downloads, registry, service
from vocula.downloads import File, Part, fetch, folder
from vocula.models import DEFAULT_MODEL
from vocula.voices import VoiceError

OLD, NEW = "a" * 40, "b" * 40
WEIGHTS = bytes(range(256)) * 9000  # More than two chunks.
CONFIG = b'{"model_type": "voxcpm2"}'


def listed(path: str, content: bytes) -> File:
    return File(path, len(content), hashlib.sha256(content).hexdigest())


def part(revision=NEW, repo="mlx-community/Model") -> Part:
    return Part(repo, revision, (listed("config.json", CONFIG), listed("model.safetensors", weights(revision))))


def weights(revision) -> bytes:
    return WEIGHTS if revision == NEW else WEIGHTS[::-1]


class ServerTest(unittest.TestCase):
    """A real web server in place of Hugging Face and GitHub, and empty folders in place of this computer's."""

    def setUp(self):
        tmp = tempfile.TemporaryDirectory()
        self.addCleanup(tmp.cleanup)
        self.home, self.shared = Path(tmp.name, "home"), Path(tmp.name, "shared")
        test = self
        self.files: dict[str, bytes] = {}
        self.asked: list = []
        self.status, self.headers, self.ranges = 200, {}, True
        self.hold, self.go_on = 0, threading.Event()  # Bytes to send before waiting for `go_on`.
        self.breaks_after: list[int] = []  # Bytes to send before the connection breaks, one for each request.

        class Handler(BaseHTTPRequestHandler):
            def do_GET(self):
                test.asked.append((self.path, dict(self.headers)))
                content = test.files.get(self.path)
                status = test.status if content is not None else 404
                start = self.headers.get("Range")
                if start and test.ranges:
                    content, status = content[int(start.removeprefix("bytes=").rstrip("-")) :], 206
                self.send_response(status)
                for name, value in test.headers.items():
                    self.send_header(name, value)
                content = content or b""
                self.send_header("Content-Length", str(len(content)))
                self.end_headers()
                if test.hold and len(content) > test.hold:
                    self.wfile.write(content[: test.hold])
                    test.go_on.wait(10)
                    content = content[test.hold :]
                if status != 304:
                    self.wfile.write(content[: test.breaks_after.pop(0)] if test.breaks_after else content)

            def log_message(self, *args):
                pass

        server = ThreadingHTTPServer(("127.0.0.1", 0), Handler)
        server.handle_error = lambda *_: None  # A download that was stopped hangs up.
        self.address = f"http://127.0.0.1:{server.server_port}"
        threading.Thread(target=server.serve_forever, args=(0.01,), daemon=True).start()
        self.addCleanup(server.server_close)
        self.addCleanup(server.shutdown)
        for patcher in (
            mock.patch.dict("os.environ", {"VOCULA_HOME": str(self.home), "HF_TOKEN": "hf_secret"}),
            mock.patch.object(downloads, "ADDRESS", self.address),
            mock.patch.object(downloads, "SHARED", self.shared),
            mock.patch.object(registry, "ADDRESS", f"{self.address}/v1.json"),
            mock.patch("time.sleep"),
        ):
            patcher.start()
            self.addCleanup(patcher.stop)

    def paths(self):
        return [path for path, _ in self.asked]


class DownloadTest(ServerTest):
    def setUp(self):
        super().setUp()
        self.publish(NEW)

    def publish(self, revision, **changed):
        base = f"/mlx-community/Model/resolve/{revision}"
        self.files[f"{base}/config.json"] = changed.get("config", CONFIG)
        self.files[f"{base}/model.safetensors"] = changed.get("weights", weights(revision))
        self.files[f"{base}/modeling.py"] = b"print('code')"

    def kept(self):
        return sorted(path.name for path in downloads.root().rglob("*") if path.is_file())

    def share(self, revision, weights=WEIGHTS):
        """What the Hugging Face library left on this computer: links to files named by their hash."""
        home = self.shared / part().name
        for name, content in (("config.json", CONFIG), ("model.safetensors", weights)):
            blob = home / "blobs" / hashlib.sha256(content).hexdigest()
            blob.parent.mkdir(parents=True, exist_ok=True)
            blob.write_bytes(content)
            link = home / "snapshots" / revision / name
            link.parent.mkdir(parents=True, exist_ok=True)
            link.symlink_to(os.path.relpath(blob, link.parent))
        return blob

    def test_only_listed_files_at_the_fixed_commit_are_asked_for(self):
        self.assertIsNone(folder(part()))
        fetch((part(),))
        base = f"/mlx-community/Model/resolve/{NEW}"
        self.assertEqual(self.paths(), [f"{base}/config.json", f"{base}/model.safetensors"])
        self.assertEqual((folder(part()) / "model.safetensors").read_bytes(), WEIGHTS)
        fetch((part(),))
        self.assertEqual(len(self.asked), 2)

    def test_requests_say_nothing_about_the_person(self):
        fetch((part(),))
        for _, headers in self.asked:
            self.assertEqual(headers.pop("User-Agent"), "Vocula")
            self.assertEqual(set(headers), {"Host", "Accept-Encoding", "Connection"})

    def test_a_file_that_is_not_the_listed_one_is_refused_and_removed(self):
        changed = b"x" + WEIGHTS[1:]
        for weights, message in ((changed, "not what Vocula expected"), (WEIGHTS + b"more", "not what")):
            self.publish(NEW, weights=weights)
            with self.assertRaisesRegex(VoiceError, message):
                fetch((part(),))
            self.assertIsNone(folder(part()))
            self.assertEqual(self.kept(), ["config.json"])

    def test_a_broken_connection_goes_on_where_it_stopped(self):
        whole = len(CONFIG)
        self.breaks_after = [whole, 1_200_000, 300_000]
        heard = []
        fetch((part(),), lambda stage, done: heard.append((stage, done)))
        self.assertEqual((folder(part()) / "model.safetensors").read_bytes(), WEIGHTS)
        ranges = [headers.get("Range") for _, headers in self.asked]
        self.assertEqual(ranges, [None, None, "bytes=1200000-", "bytes=1500000-"])
        self.assertEqual({stage for stage, _ in heard}, {"downloading"})
        self.assertEqual(heard, sorted(heard))
        self.assertEqual(heard[-1][1], part().size)

    def interrupt(self, after=1_200_000):
        """The connection ends in the middle of the large file, and does not come back."""
        self.breaks_after = [len(CONFIG), after] + [0] * (downloads.TRIES)
        with self.assertRaisesRegex(VoiceError, "Nothing is broken"):
            fetch((part(),))
        self.breaks_after = []
        self.asked.clear()
        return downloads.root() / part().name / "snapshots" / NEW / "model.safetensors.incomplete"

    def test_a_download_goes_on_after_a_failure_and_a_restart(self):
        partial = self.interrupt()
        self.assertEqual(partial.read_bytes(), WEIGHTS[:1_200_000])
        downloads.drop_partials([part()])
        heard = []
        fetch((part(),), lambda stage, done: heard.append((stage, done)))
        self.assertEqual((folder(part()) / "model.safetensors").read_bytes(), WEIGHTS)
        self.assertEqual([headers.get("Range") for _, headers in self.asked], ["bytes=1200000-"])
        self.assertEqual(heard[1], ("checking", len(CONFIG)))
        self.assertGreater(next(done for stage, done in heard[1:] if stage == "downloading"), 1_200_000)
        self.assertEqual(self.kept(), [f"{NEW}.json", "config.json", "main", "model.safetensors"])

    def test_what_is_left_of_a_download_is_checked_too(self):
        partial = self.interrupt()
        partial.write_bytes(b"x" + WEIGHTS[1:1_200_000])
        with self.assertRaisesRegex(VoiceError, "not what Vocula expected"):
            fetch((part(),))
        self.assertIsNone(folder(part()))
        fetch((part(),))
        self.assertEqual((folder(part()) / "model.safetensors").read_bytes(), WEIGHTS)

    def test_a_server_that_cannot_go_on_sends_all_of_it_again(self):
        self.interrupt()
        self.ranges = False
        fetch((part(),))
        self.assertEqual((folder(part()) / "model.safetensors").read_bytes(), WEIGHTS)

    def test_nothing_is_added_to_a_file_of_another_program(self):
        """A service that was killed between linking and checking could leave such a link."""
        partial = self.interrupt()
        for link in (os.link, os.symlink):
            other = self.home / f"other-{link.__name__}"
            other.write_bytes(WEIGHTS[:500_000])
            partial.unlink(missing_ok=True)
            link(other, partial)
            self.breaks_after = [0] * downloads.TRIES
            with self.assertRaises(VoiceError):
                fetch((part(),))
            self.breaks_after = [700_000] + [0] * downloads.TRIES
            with self.assertRaises(VoiceError):
                fetch((part(),))
            self.assertEqual(other.read_bytes(), WEIGHTS[:500_000])

    def test_a_full_disk_is_called_a_full_disk(self):
        with mock.patch.object(downloads.os, "fsync", side_effect=OSError(errno.ENOSPC, "No space left on device")):
            with self.assertRaisesRegex(VoiceError, "no space left"):
                fetch((part(),))

    def test_progress_counts_the_files_already_here(self):
        self.files.pop(f"/mlx-community/Model/resolve/{NEW}/model.safetensors")
        with self.assertRaisesRegex(VoiceError, "error 404"):
            fetch((part(),))
        self.publish(NEW)
        heard = []
        fetch((part(),), lambda stage, done: heard.append(done))
        self.assertEqual(heard[0], len(CONFIG))
        self.assertEqual(len([path for path in self.paths() if path.endswith("config.json")]), 1)

    def test_a_model_downloaded_before_is_not_downloaded_again(self):
        blob = self.share(OLD)  # The same files under another commit count too.
        heard = []
        fetch((part(),), lambda stage, done: heard.append(stage))
        self.assertEqual(self.asked, [])
        self.assertIn("checking", heard)
        self.assertTrue((folder(part()) / "model.safetensors").samefile(blob))  # It takes no space twice.
        config = self.shared / part().name / "snapshots" / OLD / "config.json"
        config.write_bytes(CONFIG[::-1])  # In place, as an editor does.
        self.assertEqual((folder(part()) / "config.json").read_bytes(), CONFIG)

    def test_a_damaged_file_of_another_program_is_neither_used_nor_changed(self):
        damaged = b"x" + WEIGHTS[1:]
        blob = self.share(NEW, damaged)
        fetch((part(),))
        self.assertEqual((folder(part()) / "model.safetensors").read_bytes(), WEIGHTS)
        self.assertEqual(blob.read_bytes(), damaged)

    def test_an_owner_the_code_does_not_know_is_refused(self):
        with self.assertRaisesRegex(ValueError, "Nothing may be fetched"):
            fetch((part(repo="someone/Model"),))
        self.assertEqual(self.asked, [])

    def test_no_file_lands_outside_the_model_folder(self):
        for path in ("../../../../evil.json", "/tmp/vocula-evil.json"):
            with self.assertRaisesRegex(ValueError, "outside"):
                fetch((Part("mlx-community/Model", NEW, (listed(path, CONFIG),)),))
        elsewhere = self.home.parent / "elsewhere"
        elsewhere.mkdir()
        snapshots = downloads.root() / part().name / "snapshots"
        snapshots.mkdir(parents=True, exist_ok=True)
        (snapshots / NEW).symlink_to(elsewhere)
        with self.assertRaisesRegex(ValueError, "outside"):
            fetch((part(),))
        self.assertEqual(list(elsewhere.iterdir()), [])
        self.assertEqual(self.asked, [])

    def test_a_link_in_place_of_a_file_is_replaced_not_followed(self):
        victim = downloads.root() / "victim"
        target = downloads.root() / part().name / "snapshots" / NEW / "config.json"
        target.parent.mkdir(parents=True)
        victim.write_text("keep")
        target.symlink_to(victim)
        fetch((part(),))
        self.assertEqual((victim.read_text(), target.read_bytes()), ("keep", CONFIG))

    def test_an_installed_model_changes_only_when_asked(self):
        self.publish(OLD)
        fetch((part(OLD),))
        self.assertEqual(folder(part(NEW)).name, OLD)
        (folder(part(NEW)) / "model.safetensors").unlink()
        self.assertIsNone(folder(part(NEW)))  # An older one has to be whole too.

    def test_the_parts_of_a_model_are_installed_and_changed_together(self):
        def both(revision):
            return part(revision), Part("mlx-community/Second", revision, (listed("second.json", revision.encode()),))

        spec = dataclasses.replace(registry.Registry().specs["chatterbox"], parts=both(OLD))
        self.publish(OLD)
        with self.assertRaises(VoiceError):
            fetch(both(OLD))
        self.assertIsNone(spec.folder())
        self.files[f"/mlx-community/Second/resolve/{OLD}/second.json"] = OLD.encode()
        fetch(both(OLD))
        self.assertTrue(spec.folder())
        with self.assertRaises(VoiceError):  # The first part of the new version is there, the second is not.
            fetch(both(NEW))
        self.assertEqual([folder(one).name for one in both(NEW)], [OLD, OLD])
        (folder(both(OLD)[1]) / "second.json").unlink()
        self.assertIsNone(spec.folder())  # The first part alone is no model.

    def test_only_a_download_that_nothing_lists_any_more_is_given_up(self):
        self.publish(OLD)
        fetch((part(OLD),))
        self.interrupt()
        downloads.drop_partials([part(NEW)])
        self.assertIn("model.safetensors.incomplete", self.kept())
        downloads.drop_partials([])
        self.assertNotIn("model.safetensors.incomplete", self.kept())
        self.assertEqual(folder(part()).name, OLD)  # A whole model stays, whatever is listed.

    def test_half_downloaded_files_of_an_older_version_are_deleted(self):
        blobs = self.shared / part().name / "blobs"
        blobs.mkdir(parents=True)
        for path in (blobs / "old.incomplete", blobs / "active.incomplete", blobs / "finished"):
            path.touch()
        for name in ("old.incomplete", "finished"):
            os.utime(blobs / name, (0, 0))
        fetch((part(),))
        self.assertEqual(sorted(path.name for path in blobs.iterdir()), ["active.incomplete", "finished"])

    def test_it_never_leaves_an_encrypted_connection(self):
        opener = downloads._opener
        request = downloads.urllib.request.Request("https://huggingface.co/a")
        handler = next(h for h in opener.handlers if isinstance(h, downloads._Redirects))
        answer = (None, 302, "Found", {})
        self.assertIsNone(handler.redirect_request(request, *answer, "http://cdn.example/a"))
        self.assertTrue(handler.redirect_request(request, *answer, "https://cdn.example/a"))

    def test_a_library_finds_the_files_by_name_without_a_network(self):
        # Chatterbox asks for its second repository like this on every load.
        fetch((part(),))
        code = """
from unittest import mock
from vocula import service
with mock.patch.object(service, "QuickServer", side_effect=OSError):
    service.main()  # It ends here, because another service has the port.
from huggingface_hub import constants, snapshot_download
print(snapshot_download("mlx-community/Model", allow_patterns=["*.safetensors"]), constants.HF_HUB_OFFLINE)
"""
        done = subprocess.run([sys.executable, "-c", code], capture_output=True, text=True, check=True)
        self.assertEqual(done.stdout.split(), [str(folder(part()).resolve()), "True"])


class RegistryTest(ServerTest):
    def setUp(self):
        super().setUp()
        self.data = json.loads(registry.SHIPPED.read_text())
        self.shipped_serial = self.data["serial"]
        self.data["serial"] += 1
        printer = mock.patch("builtins.print")
        self.printed = printer.start()
        self.addCleanup(printer.stop)

    def model(self, name="chatterbox"):
        return next(model for model in self.data["models"] if model["id"] == name)

    def publish(self, content=None):
        self.files["/v1.json"] = json.dumps(self.data).encode() if content is None else content

    def refreshed(self):
        known = registry.Registry()
        known.refresh()
        return known

    def assert_refused(self, why, content=None):
        self.publish(content)
        known = self.refreshed()
        self.assertEqual(known.serial, self.shipped_serial)
        self.assertEqual(known.specs, registry.Registry().specs)
        self.assertIn(why, self.printed.call_args.args[0])

    def test_the_shipped_copy_is_the_repositorys(self):
        source = Path(__file__).parents[2] / "registry"
        self.assertEqual(registry.SHIPPED.read_bytes(), (source / "v1.json").read_bytes())
        self.assertEqual(registry.SCHEMA.read_bytes(), (source / "v1.schema.json").read_bytes())

    def test_a_newer_copy_is_used_and_kept(self):
        self.model()["name"] = "Chatterbox Two"
        self.publish()
        self.assertEqual(self.refreshed().specs["chatterbox"].label, "Chatterbox Two")
        # Also after a restart without a network.
        self.files.clear()
        self.assertEqual(registry.Registry().specs["chatterbox"].label, "Chatterbox Two")

    def test_it_asks_once_a_day_and_only_for_changes(self):
        self.headers = {"ETag": '"one"'}
        self.publish()
        known = self.refreshed()
        known.refresh()
        registry.Registry().refresh()
        self.assertEqual(len(self.asked), 1)
        self.assertEqual(set(self.asked[0][1]), {"Host", "Accept-Encoding", "Connection", "User-Agent"})
        self.assertEqual(self.asked[0][1]["User-Agent"], "Vocula")
        self.status = 304
        tomorrow = registry.time.time() + registry.CHECK_SECONDS + 1
        with mock.patch.object(registry.time, "time", return_value=tomorrow):
            known.refresh()
            known.refresh()
        self.assertEqual(len(self.asked), 2)
        self.assertEqual(self.asked[1][1]["If-None-Match"], '"one"')
        self.assertEqual(known.serial, self.data["serial"])

    def test_without_a_network_it_asks_again_soon(self):
        known = self.refreshed()
        known.refresh()
        self.assertEqual(len(self.asked), 2)
        self.assertIn(DEFAULT_MODEL, known.specs)

    def test_an_older_copy_is_refused(self):
        self.publish()
        self.refreshed()
        self.data["serial"] -= 1
        self.publish()
        known = registry.Registry()
        known._checked = 0
        known.refresh()
        self.assertEqual(known.serial, self.shipped_serial + 1)
        self.assertIn("older", self.printed.call_args.args[0])

    def test_an_app_update_wins_over_an_older_saved_copy(self):
        self.headers = {"ETag": '"old"'}
        self.publish()
        self.refreshed()
        update = self.home / "update.json"
        update.write_text(json.dumps(self.data | {"serial": self.data["serial"] + 1}))
        with mock.patch.object(registry, "SHIPPED", update):
            known = registry.Registry()
        # Without the old ETag, which would only say that the old file did not change.
        self.assertEqual((known.serial, known._etag), (self.data["serial"] + 1, ""))

    def test_a_damaged_saved_copy_is_ignored(self):
        self.home.mkdir()
        for content in ("not json", "[]", '{"content": "{}"}'):
            (self.home / "registry.json").write_text(content)
            self.assertIn(DEFAULT_MODEL, registry.Registry().specs)

    def test_a_large_file_and_another_host_are_refused(self):
        self.assert_refused("too large", b" " * (registry.MAX_BYTES + 1))
        self.publish()
        self.status, self.headers = 302, {"Location": self.address.replace("127.0.0.1", "localhost") + "/other.json"}
        self.files["/other.json"] = self.files["/v1.json"]
        (self.home / "registry.json").unlink()
        self.asked.clear()
        self.assertEqual(self.refreshed().serial, self.shipped_serial)
        self.assertEqual(self.paths(), ["/v1.json"])

    def test_unknown_fields_pass(self):
        self.data["news"] = {"any": 1}
        self.model()["stars"] = 5
        self.model()["builds"][0]["parts"][0]["files"][0]["mode"] = "0777"
        self.publish()
        self.assertEqual(self.refreshed().specs, registry.Registry().specs)

    def test_what_this_version_does_not_know_leaves_out_only_that_build(self):
        unknown = {"adapter": "new", "runtime": "onnx", "devices": ["watch"], "needs_vocula": "99.0.0"}
        for field, value in unknown.items():
            with self.subTest(field):
                data = copy.deepcopy(self.data)
                next(m for m in data["models"] if m["id"] == "chatterbox")["builds"][0][field] = value
                found = registry.specs(registry.read(json.dumps(data)))
                self.assertNotIn("chatterbox", found)
                self.assertIn(DEFAULT_MODEL, found)
        self.model()["kind"] = "singing"
        self.assertNotIn("chatterbox", registry.specs(registry.read(json.dumps(self.data))))

    def test_an_owner_the_code_does_not_allow_is_left_out(self):
        self.model()["builds"][0]["parts"][1]["repo"] = "someone/S3TokenizerV2"
        self.publish()
        self.assertNotIn("chatterbox", self.refreshed().specs)

    def test_a_listening_model_cannot_pose_as_a_voice(self):
        self.model()["builds"][0]["adapter"] = "whisper"
        self.assertNotIn("chatterbox", registry.specs(registry.read(json.dumps(self.data))))

    def test_a_wrong_part_drops_the_whole_file(self):
        def change(**fields):
            def apply(data):
                build = next(m for m in data["models"] if m["id"] == "chatterbox")["builds"][0]
                build["parts"][0]["files"][0] |= fields

            return apply

        def part_of(**fields):
            return lambda data: data["models"][0]["builds"][0]["parts"][0].update(fields)

        def again(data, **fields):
            """The first build once more, with its files from elsewhere in the same repository."""
            build = copy.deepcopy(data["models"][0]["builds"][0])
            build["parts"][0].update(fields)
            data["models"][1]["builds"].append(build | {"id": "another"})

        withdrawn = {"status": "withdrawn", "withdrawn": {"date": "2027-01-02", "reason": "Licence."}}
        wrong = {
            "up": change(path="../evil.json"),
            "up inside": change(path="a/../../evil.json"),
            "absolute": change(path="/etc/evil.json"),
            "home": change(path="~/evil.json"),
            "windows": change(path="..\\evil.json"),
            "hidden": change(path=".evil.json"),
            "python": change(path="modeling.py"),
            "pickle": change(path="model.pt"),
            "loose bin": change(path="pytorch_model.bin"),
            "line break": change(path="config.json\n"),
            "query": change(path="config.json?x=1.json"),
            "no size": change(bytes=0),
            "hash": change(sha256="0" * 63),
            "hash line break": change(sha256="0" * 64 + "\n"),
            "branch": part_of(revision="main"),
            "address": part_of(repo="https://evil.example/a"),
            "repo up": part_of(repo="mlx-community/../a"),
            "repo line break": part_of(repo="mlx-community/a\n"),
            "version": lambda data: data.update(schema=2),
            "no default": lambda data: data["models"].pop(0),
            "twice": lambda data: data["models"].append(data["models"][0]),
            # A new person would have no model that works.
            "no default offered": lambda data: data["models"][0].update(withdrawn),
            "no speech model offered": lambda data: data["models"][-1].update(withdrawn),
            "two commits": lambda data: again(data, revision=NEW),
            "two lists of files": lambda data: again(data, files=data["models"][0]["builds"][0]["parts"][0]["files"][:1]),
        }
        for name, apply in wrong.items():
            with self.subTest(name):
                data = copy.deepcopy(self.data)
                apply(data)
                with self.assertRaises(ValueError):
                    registry.specs(registry.read(json.dumps(data)))
        for content in ("", "[]", "null", "[" * 100_000, '{"schema": 1}'):
            with self.subTest(content[:20]), self.assertRaises(ValueError):
                registry.read(content)
        self.assert_refused("not used", b"\xff\xfe")

    def test_a_withdrawn_model_is_offered_to_nobody_and_stays_for_who_has_it(self):
        self.model().update(status="withdrawn", withdrawn={"date": "2027-01-02", "reason": "Licence."})
        self.publish()
        state = service.State()
        state.registry.refresh()
        self.assertNotIn("chatterbox", [view["id"] for view in service.models_view(state)])
        with mock.patch("vocula.models.folder", return_value=self.home):
            self.assertIn("chatterbox", [view["id"] for view in service.models_view(state)])

    def test_the_apps_get_every_field_they_need(self):
        view = {view["id"]: view for view in service.models_view(service.State())}
        self.assertEqual(list(view), ["voxcpm2-8bit", "voxcpm2-4bit", "voxcpm2-bf16", "qwen3-tts", "chatterbox"])
        self.assertEqual(
            {**view["voxcpm2-8bit"], "codes": None, "languages": None, "left": None},
            {"id": "voxcpm2-8bit", "label": "VoxCPM2 8-bit", "languages": None, "codes": None, "download_gb": 3.2,
             "tested": True, "styles": True, "default": True, "loaded": False,
             "state": "missing", "installed": False, "newest": False, "left": None, "done": 0, "error": None},
        )
        # Apps that are already installed cannot read the answer without this text.
        self.assertIsInstance(view["chatterbox"]["languages"], str)


class StartTest(ServerTest):
    """What the service does by itself when it starts."""

    def start(self) -> service.State:
        """Run the service, whose server ends at once, and wait for what it began."""
        kept = []
        before = set(threading.enumerate())
        with (
            mock.patch.object(service, "QuickServer"),
            mock.patch.object(service.State, "unload_when_idle"),
            mock.patch.object(registry.Registry, "keep_fresh", registry.Registry.refresh),
            mock.patch.object(service, "make_handler", side_effect=lambda state, *_: kept.append(state)),
        ):
            service.main()
            kept[0].shelf.worker.shutdown()
            for thread in set(threading.enumerate()) - before:
                thread.join(10)
        return kept[0]

    def share(self, parts):
        for one in parts:
            for file, content in zip(one.files, (CONFIG, WEIGHTS)):
                path = self.shared / one.name / "snapshots" / one.revision / file.path
                path.parent.mkdir(parents=True, exist_ok=True)
                path.write_bytes(content)

    def setUp(self):
        super().setUp()
        listen = registry.Registry().specs[registry.STT_MODEL]
        small = {registry.STT_MODEL: dataclasses.replace(listen, parts=(part(),))}
        patcher = mock.patch.object(registry, "specs", lambda data: small)
        patcher.start()
        self.addCleanup(patcher.stop)

    def test_it_asks_for_the_newest_list(self):
        with mock.patch("builtins.print"):
            self.start()
        self.assertEqual(self.paths(), ["/v1.json"])

    def test_a_speech_model_from_before_an_update_is_ready_without_a_network(self):
        self.share([part()])
        with mock.patch("builtins.print"):
            state = self.start()
            self.assertEqual(state.stt_status()["state"], "ready")
            self.assertEqual(self.paths(), ["/v1.json"])
            # What the person removed since does not come back.
            shutil.rmtree(downloads.root() / part().name)
            self.assertEqual(self.start().stt_status()["state"], "missing")

    def test_a_damaged_or_half_model_is_not_taken_over(self):
        self.share([part()])
        weights = self.shared / part().name / "snapshots" / NEW / "model.safetensors"
        for content in (WEIGHTS[:-1], WEIGHTS[::-1]):
            weights.write_bytes(content)
            shutil.rmtree(self.home, ignore_errors=True)
            with mock.patch("builtins.print"):
                self.assertEqual(self.start().stt_status()["state"], "missing")
            self.assertEqual(self.paths(), ["/v1.json"])
            self.asked.clear()


class CheckTest(unittest.TestCase):
    """What stops a wrong file before it is merged."""

    def setUp(self):
        tmp = tempfile.TemporaryDirectory()
        self.addCleanup(tmp.cleanup)
        self.old = Path(tmp.name, "old.json")
        self.data = json.loads(registry.SHIPPED.read_text())
        self.data["serial"] -= 1

    def check(self, old=None) -> str:
        """What it says about the repository's file, as a change of `old`. Empty if it is right."""
        script = Path(__file__).parents[2] / "registry" / "check.py"
        self.old.write_text(json.dumps(self.data) if old is None else old)
        return subprocess.run([sys.executable, script, self.old], capture_output=True, text=True).stderr

    def part(self):
        return self.data["models"][0]["builds"][0]["parts"][0]

    def test_a_right_change_passes(self):
        self.assertEqual(self.check(), "")
        self.assertEqual(self.check(registry.SHIPPED.read_text()), "")

    def test_a_change_without_a_higher_serial_is_refused(self):
        self.data["serial"] += 1
        self.assertIn("serial has to be higher", self.check())

    def test_people_who_have_a_model_keep_its_entry_and_its_files(self):
        listed_ = self.part()["files"].pop()
        self.assertIn("but not its commit", self.check())
        self.part()["revision"] = OLD
        self.assertEqual(self.check(), "")  # An update.
        self.part()["files"].append(listed_)
        self.part()["repo"] = "mlx-community/Another"
        self.assertIn("a build of their own", self.check())
        self.data["models"][0]["builds"][0]["id"] = "gone"
        self.assertIn("withdraw its model instead", self.check())


if __name__ == "__main__":
    unittest.main()

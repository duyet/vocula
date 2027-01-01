"""The Blood core against the Python rules it stands in for.

Build the library with core/build.sh, then from engine/:
    uv run python -m unittest discover -s ../core/tests
"""

import json
import math
import random
import unittest

import numpy as np

from vocula import audio, core, models, voices

RATES = (8000, 16000, 24000, 44100, 48000)
WORDS = (
    "a ok Hello world. Really? Yes! wait… Chào buổi sáng. Đường xa quá! 今天天气很好。 こんにちは！ 안녕하세요? "
    "e.g. 3.14 \n \n\n \t \u3000 \xa0 . ! ? … 。 ！ ？ x\u2028y z\r\n 😀 µ Ω ẞ İ"
).split(" ")


def takes_of_sound(count=400):
    """Speech-like clips: silence, noise floors, clipping, short and long, at every rate."""
    noise = np.random.default_rng(7)
    for index in range(count):
        rate = RATES[index % len(RATES)]
        seconds = [0, 0.01, 0.5, 1.9, 2.0, 2.1, 4, 7, 15, 16, 30][index % 11] * noise.uniform(0.9, 1.1)
        level = [0, 0.001, 0.008, 0.05, 0.2, 0.9, 1.2][index % 7]
        floor = [0, 1e-5, 0.0005, 0.005, 0.05][index % 5]
        quiet = int(rate * noise.uniform(0, 1))
        t = np.arange(int(seconds * rate)) / rate
        voiced = level * np.sin(2 * np.pi * 190 * t) * (0.3 + 0.7 * np.abs(np.sin(2 * np.pi * 2.3 * t)))
        samples = np.concatenate([np.zeros(quiet), voiced, np.zeros(quiet)])
        samples = samples + noise.normal(0, floor, len(samples))
        yield samples.astype("float32"), rate


def takes_near_the_limits():
    """Clips a little either side of each limit: level, clipped share, speech seconds and noise."""
    noise = np.random.default_rng(9)
    rate = 16000

    def clip(seconds, level, floor, loud_samples=0):
        t = np.arange(int(seconds * rate)) / rate
        samples = np.concatenate(
            [np.zeros(rate // 2), level * np.sin(2 * np.pi * 190 * t), np.zeros(rate // 2)]
        ) + noise.normal(0, floor, int(seconds * rate) + rate // 2 * 2)
        samples[rate : rate + loud_samples] = 1.0
        return samples.astype("float32"), rate

    for level in np.geomspace(0.008, 0.016, 60):  # -45 to -39 dB, around -42.
        yield clip(3, level, 1e-6)
    for loud in range(40, 90, 2):  # Around one sample in a thousand.
        yield clip(3, 0.2, 1e-6, loud)
    for seconds in np.linspace(1.6, 2.4, 40):  # Around two seconds of speech.
        yield clip(seconds, 0.2, 1e-6)
    for floor in np.geomspace(0.005, 0.03, 60):  # Around 20 dB over the noise.
        yield clip(3, 0.2, floor)


@unittest.skipUnless(core.loaded, "the Blood core is not built")
class ParityTest(unittest.TestCase):
    def test_measurements_match_numpy(self):
        for samples, rate in [*takes_of_sound(), *takes_near_the_limits()]:
            with self.subTest(samples=len(samples), rate=rate):
                ours, theirs = core.measure(samples, rate), audio._measure(samples, rate)
                for name, a, b in zip("level snr clipped seconds".split(), ours, theirs):
                    self.assertTrue(math.isclose(a, b, abs_tol=2e-5), (name, a, b))
                self.assertEqual(ours[4:], theirs[4:])  # Score and issue.
                self.assertEqual(core.trim_bounds(samples, rate), audio._trim_bounds(samples, rate))
                self.assertEqual(core.speech_present(samples, rate), audio._speech_present(samples, rate))

    def test_samples_that_are_not_numbers_are_treated_the_same(self):
        for bad in (np.nan, np.inf, -np.inf):
            samples = np.full(48000, 0.1, dtype="float32")
            samples[100] = bad
            with self.subTest(bad=bad), np.errstate(all="ignore"):
                self.assertEqual(
                    json.dumps(core.measure(samples, 48000)), json.dumps(audio._measure(samples, 48000))
                )

    def test_resampling_matches(self):
        noise = np.random.default_rng(13)
        for size in (1, 2, 3, 7, 100, 4410, 48000, 48001):
            samples = noise.uniform(-1, 1, size).astype("float32")
            for rate in RATES + (11025, 96000):
                for target in (16000, 24000, 48000):
                    if rate != target:
                        with self.subTest(size=size, rate=rate, target=target):
                            ours = core.resample(samples, rate, target)
                            np.testing.assert_array_equal(ours, audio._resample(samples, rate, target))

    def test_chunks_match(self):
        pick = random.Random(3)
        for _ in range(4000):
            text = pick.choice(["", " "]).join(pick.choice(WORDS) for _ in range(pick.randrange(0, 40)))
            text = text if pick.random() < 0.5 else " ".join(text)
            limit, lead = pick.choice([1, 10, 40, 220]), pick.random() < 0.5
            with self.subTest(text=text, limit=limit, lead=lead):
                self.assertEqual(
                    core.split_text(text, limit, lead), models._split_text(text, limit, lead)
                )

    def test_every_character_picks_the_same_language(self):
        for point in range(0x110000):
            if not 0xD800 <= point <= 0xDFFF and core.detect_language(chr(point)) != voices._detect_language(chr(point)):
                self.fail(f"U+{point:04X}")

    def test_mixed_scripts_pick_the_same_language(self):
        pick = random.Random(5)
        alphabet = "a Z đ ạ Ắ ô é あ 漢 한 ไ ກ ក မ Ω µ ש ع ह ж \ud800".split(" ")
        for _ in range(3000):
            text = " ".join(pick.choice(alphabet) for _ in range(pick.randrange(0, 8)))
            with self.subTest(text=text):
                self.assertEqual(core.detect_language(text), voices._detect_language(text))

    def test_the_same_takes_are_chosen(self):
        pick = random.Random(11)
        for _ in range(3000):
            takes = [
                {
                    "id": str(index),
                    "language": pick.choice(["en", "vi"]),
                    "transcript": pick.choice(["", "words"]),
                    "quality": {
                        "issue": pick.choice([None, None, None, "Clipping."]),
                        "score": pick.choice([0, 40, 80, 80, 100]),
                        "seconds": pick.choice([0.0, 2.0, 4.5, 6.0, 9.1, 12.0, 17.9, 30.0]),
                    },
                }
                for index in range(pick.randrange(0, 12))
            ]
            language = pick.choice(["en", "vi", "fr"])
            with self.subTest(takes=takes, language=language):
                chosen = voices.pick_takes(takes, language)
                self.assertEqual(chosen, voices._pick_takes(takes, language))

    def test_the_engine_uses_the_core(self):
        self.assertEqual(models.split_text("Chào. Bạn khỏe không?", lead=True), ["Chào.", "Bạn khỏe không?"])
        with self.assertRaises(ValueError):
            audio.measure(np.zeros(10, dtype="float32"), 0)


if __name__ == "__main__":
    unittest.main()

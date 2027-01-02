import math
import sys
import unittest
from pathlib import Path

sys.path.insert(0, str(Path(__file__).resolve().parent.parent))

from scoring import align, average, by_speaker, compare, detectable, error_rate, failures, interval, normalise, seed_noise


def edits(wanted: str, heard: str) -> dict:
    return align(wanted.split(), heard.split())


class NormaliseTest(unittest.TestCase):
    """A transcriber may write a right answer in its own way. That must not count against the voice."""

    def same(self, language, *spellings):
        self.assertEqual(len({normalise(s, language) for s in spellings}), 1, [normalise(s, language) for s in spellings])

    def test_english_numbers(self):
        self.same("en", "The train leaves at 7:45.", "the train leaves at seven forty-five")
        self.same("en", "two tickets cost 36 dollars,", "2 tickets cost $36")
        self.same("en", "1,250 people", "1250 people")
        self.same("en", "10%", "ten percent")

    def test_vietnamese_numbers(self):
        self.same("vi", "Hai vé hết ba trăm sáu mươi nghìn đồng", "2 vé hết 360.000 đồng", "hai vé hết 360 ngàn đồng")
        self.same("vi", "bảy giờ bốn mươi lăm phút", "7 giờ 45 phút")

    def test_vietnamese_spelling(self):
        self.same("vi", "Hòa thuỷ", "hoà thủy")
        # A wrong tone is a wrong word.
        self.assertNotEqual(normalise("chìa khóa", "vi"), normalise("chia khoa", "vi"))
        # The same letters stored in pieces, as macOS does.
        self.same("vi", "tiếng", "tie\u0302\u0301ng")


class AlignTest(unittest.TestCase):
    def test_counts_every_kind_of_error(self):
        self.assertEqual(edits("a b c d", "a x c")["errors"], 2)
        self.assertEqual(edits("a b", "a b c")["errors"], 1)
        self.assertEqual(edits("a b", "")["errors"], 2)

    def test_tells_a_missing_end_from_a_missing_middle(self):
        self.assertEqual(edits("one two three four five", "one two three")["missing_end"], 2)
        self.assertEqual(edits("one two three four five", "one four five")["missing_end"], 0)
        self.assertEqual(edits("one two", "one two two two two")["extra_end"], 3)


class FailureTest(unittest.TestCase):
    def clip(self, heard, seconds):
        text = "one two three four five six"
        return {"text": text, "language": "en", "heard": heard, "speech_seconds": seconds, **edits(text, heard)}

    def test_each_failure(self):
        good = "one two three four five six"
        find = lambda *clip: failures(self.clip(*clip), pace=13.5)  # Two seconds of speech.
        self.assertEqual(find(good, 2), [])
        self.assertEqual(find("", 0), ["empty"])
        self.assertEqual(find("one two three", 1), ["cut off"])
        self.assertEqual(find(good, 9), ["runaway"])
        self.assertEqual(failures({"error": "boom"}, 13.5), ["error"])


class AggregateTest(unittest.TestCase):
    def rows(self, scores):
        """{speaker: [score of seed 1, score of seed 2]}"""
        return [{"speaker": s, "text_id": "t", "seed": seed, "similarity": v}
                for s, values in scores.items() for seed, v in enumerate(values, 1)]

    def test_long_sentences_weigh_more(self):
        clips = [{"word_errors": 1, "word_total": 1}, {"word_errors": 0, "word_total": 9}]
        self.assertEqual(error_rate(clips), 0.1)

    def test_a_failed_clip_has_no_similarity_to_average(self):
        clips = self.rows({"a": [0.8, None], "b": [None, None]})
        found = by_speaker(clips, average("similarity"))
        self.assertEqual(found["a"], 0.8)
        self.assertTrue(math.isnan(found["b"]))

    def test_interval_is_over_speakers(self):
        middle, half = interval([0.7, 0.8, 0.9])
        self.assertAlmostEqual(middle, 0.8)
        self.assertAlmostEqual(half, 4.303 * 0.1 / math.sqrt(3), places=3)

    def test_pairing_removes_the_speaker(self):
        """Speakers differ a lot, the models by a steady 0.1: that must be a clear difference."""
        base = self.rows({"a": [0.5, 0.5], "b": [0.7, 0.7], "c": [0.9, 0.9]})
        better = self.rows({"a": [0.6, 0.6], "b": [0.8, 0.8], "c": [1.0, 1.0], "d": [0.1, 0.1]})
        found = compare(better, base, average("similarity"))
        self.assertEqual(found["speakers"], 3)
        self.assertAlmostEqual(found["difference"], 0.1)
        self.assertAlmostEqual(found["half"], 0)

    def test_noisier_speakers_hide_more(self):
        self.assertLess(detectable([0.1, 0.11, 0.12]), detectable([0.0, 0.1, 0.2]))
        self.assertTrue(math.isnan(detectable([0.1])))

    def test_seed_noise_is_zero_when_seeds_agree(self):
        self.assertAlmostEqual(seed_noise(self.rows({"a": [0.5, 0.5], "b": [0.7, 0.7]}), average("similarity")), 0)
        self.assertGreater(seed_noise(self.rows({"a": [0.5, 0.6], "b": [0.7, 0.6]}), average("similarity")), 0)


if __name__ == "__main__":
    unittest.main()

"""Models worth measuring that the app does not offer. Adding one is one line, like in the engine's SPECS."""

from vocula.models import QWEN_CODES, Spec, _audio_only, _with_transcript

CANDIDATES = [
    Spec("zonos3-mini", "ZONOS3-Mini", "mlx-community/ZONOS3-Mini", 1.4, "incl. Vietnamese", ("en", "vi"), _audio_only),
    Spec("qwen3-tts-1.7b-4bit", "Qwen3-TTS 1.7B 4-bit", "mlx-community/Qwen3-TTS-12Hz-1.7B-Base-4bit", 2.3,
         "10 languages, no Vietnamese", QWEN_CODES, _with_transcript, needs_transcript=True),
]

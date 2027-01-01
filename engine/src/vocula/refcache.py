"""Encode a cloning reference once instead of on every sentence.

VoxCPM2 in mlx-audio 0.6.13 encodes the same clip again, twice, for each sentence it speaks.
This wraps that private method on one loaded model, so the cache goes when the model does.
"""

import hashlib
import inspect
from collections import OrderedDict
from pathlib import Path

# Each voice and language needs two: the clip is padded on the right and on the left.
MAX_ENTRIES = 8
# The method is private. Any other signature means the library changed: leave it alone.
EXPECTED = [("audio_input", inspect.Parameter.empty), ("padding_mode", "right"), ("trim_silence_vad", False)]


def cache_reference_encoding(model) -> OrderedDict | None:
    """Cache `model._encode_wav` by file content. Return the cache, or None if not applied."""
    encode = getattr(model, "_encode_wav", None)
    if not callable(encode):
        return None
    if [(p.name, p.default) for p in inspect.signature(encode).parameters.values()] != EXPECTED:
        return None

    import mlx.core as mx

    cache: OrderedDict = OrderedDict()

    def digest(path: str) -> bytes:
        return hashlib.sha256(Path(path).read_bytes()).digest()

    def cached(audio_input, padding_mode="right", trim_silence_vad=False):
        if not isinstance(audio_input, str):
            return encode(audio_input, padding_mode, trim_silence_vad)
        # By content: a voice's reference keeps its path and is rewritten when takes change.
        content = digest(audio_input)
        key = (content, padding_mode, trim_silence_vad)
        if key in cache:
            cache.move_to_end(key)
            return cache[key]
        features = encode(audio_input, padding_mode, trim_silence_vad)
        mx.eval(features)
        # Not if another request rewrote the clip while it was being read.
        if digest(audio_input) == content:
            cache[key] = features
            while len(cache) > MAX_ENTRIES:
                cache.popitem(last=False)
        return features

    model._encode_wav = cached
    return cache

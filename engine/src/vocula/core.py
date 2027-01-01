"""The Blood core: core/*.blood built into a C library by core/build.sh.

`loaded` is False when the library has not been built, as in a `uv tool install`, and the Python
version of each rule runs instead. core/tests/test_parity.py holds the two together.
`VOCULA_CORE` names another library, or is `off`.
"""

import ctypes
import os
import re
from pathlib import Path

import numpy as np


class _Quality(ctypes.Structure):
    _fields_ = [
        ("seconds", ctypes.c_double),
        ("level_db", ctypes.c_double),
        ("snr_db", ctypes.c_double),
        ("clipped", ctypes.c_double),
        ("score", ctypes.c_int32),
        ("issue", ctypes.c_int32),
    ]


_PTR, _SIZE = ctypes.c_void_p, ctypes.c_size_t
_BUFFER = (_PTR, _SIZE)  # A Blood slice is a pointer and a length.
_SIGNATURES = {
    "vc_measure": (ctypes.c_bool, [*_BUFFER, ctypes.c_uint32, ctypes.POINTER(_Quality)]),
    "vc_trim_bounds": (
        None,
        [*_BUFFER, ctypes.c_uint32, ctypes.POINTER(ctypes.c_uint64), ctypes.POINTER(ctypes.c_uint64)],
    ),
    "vc_resample": (ctypes.c_uint64, [*_BUFFER, ctypes.c_uint32, ctypes.c_uint32, *_BUFFER]),
    "vc_speech_present": (ctypes.c_bool, [*_BUFFER, ctypes.c_uint32]),
    "vc_split_text": (ctypes.c_int64, [*_BUFFER, ctypes.c_uint64, ctypes.c_bool, *_BUFFER]),
    "vc_detect_language": (ctypes.c_bool, [*_BUFFER, *_BUFFER]),
    "vc_pick_takes": (
        ctypes.c_uint64,
        [*_BUFFER, *_BUFFER, *_BUFFER, ctypes.c_double, ctypes.c_double, *_BUFFER],
    ),
}


def _load() -> ctypes.CDLL | None:
    path = os.environ.get("VOCULA_CORE")
    if path == "off":
        return None
    if not path:
        root = Path(__file__).resolve().parents[3]  # The repository, in a checkout.
        built = root / "core" / "build" / "libvocula_core.dylib"
        if not (root / "core" / "package.blood").is_file() or not built.is_file():
            return None
        path = str(built)
    library = ctypes.CDLL(path)
    for name, (result, arguments) in _SIGNATURES.items():
        function = getattr(library, name)
        function.restype, function.argtypes = result, arguments
    library.blood_last_trap_msg.restype = ctypes.c_char_p
    return library


_library = _load()
loaded = _library is not None


def _call(name: str, *arguments):
    result = getattr(_library, name)(*arguments)
    # A trap inside Blood ends the call with a zero result, not the process, so it is asked for.
    if _library.blood_last_trap_code() != 0:
        raise RuntimeError(_library.blood_last_trap_msg().decode(errors="replace"))
    return result


def _array(values, dtype) -> tuple[int, int, np.ndarray]:
    """A pointer and length for a slice, and the array that must stay alive during the call."""
    array = np.ascontiguousarray(values, dtype=dtype)
    return array.ctypes.data, array.size, array


def measure(samples: np.ndarray, rate: int) -> tuple[float, float, float, float, int, int]:
    """Level, signal to noise, clipped share, speech seconds, score and issue code of a take."""
    pointer, size, _keep = _array(samples, np.float32)
    quality = _Quality()
    if not _call("vc_measure", pointer, size, rate, ctypes.byref(quality)):
        raise ValueError("The sample rate cannot be zero.")
    return (
        quality.level_db,
        quality.snr_db,
        quality.clipped,
        quality.seconds,
        quality.score,
        quality.issue,
    )


def trim_bounds(samples: np.ndarray, rate: int) -> tuple[int, int]:
    pointer, size, _keep = _array(samples, np.float32)
    start, end = ctypes.c_uint64(), ctypes.c_uint64()
    _call("vc_trim_bounds", pointer, size, rate, ctypes.byref(start), ctypes.byref(end))
    return start.value, end.value


def speech_present(samples: np.ndarray, rate: int) -> bool:
    pointer, size, _keep = _array(samples, np.float32)
    return _call("vc_speech_present", pointer, size, rate)


def resample(samples: np.ndarray, rate: int, target: int) -> np.ndarray:
    pointer, size, _keep = _array(samples, np.float32)
    out = np.zeros(size * target // rate + 2, dtype=np.float32)
    length = _call("vc_resample", pointer, size, rate, target, out.ctypes.data, out.size)
    if length > out.size:
        raise RuntimeError("The audio could not be resampled.")
    return out[:length]


def _utf8(text: str) -> tuple[int, int, np.ndarray]:
    # A lone surrogate, which JSON can carry, is not UTF-8.
    data = re.sub("[\ud800-\udfff]", "\ufffd", text).encode()
    return _array(np.frombuffer(data, dtype=np.uint8), np.uint8)


def split_text(text: str, limit: int, lead: bool) -> list[str]:
    pointer, size, _keep = _utf8(text)
    out = ctypes.create_string_buffer(size + 1)  # The chunks are never longer than the text.
    length = _call("vc_split_text", pointer, size, limit, lead, out, size + 1)
    if not 0 <= length <= size:
        raise RuntimeError("The text could not be split.")
    return out.raw[:length].decode().split("\n") if length else []


def detect_language(text: str) -> str:
    pointer, size, _keep = _utf8(text)
    out = ctypes.create_string_buffer(2)
    if not _call("vc_detect_language", pointer, size, out, 2):
        raise RuntimeError("The language could not be detected.")
    return out.raw.decode()


USABLE, IN_LANGUAGE, TRANSCRIBED = 1, 2, 4


def pick_takes(
    seconds: list[float], scores: list[int], flags: list[int], most: float, target: float
) -> list[int]:
    """The positions of the chosen takes, in the order they are to be joined."""
    seconds_ptr, count, _a = _array(seconds, np.float64)
    scores_ptr, _, _b = _array(scores, np.int32)
    flags_ptr, _, _c = _array(flags, np.uint8)
    out = np.zeros(count, dtype=np.uint64)
    chosen = _call(
        "vc_pick_takes",
        seconds_ptr, count, scores_ptr, count, flags_ptr, count, most, target, out.ctypes.data, count,
    )
    return [int(index) for index in out[:chosen]]

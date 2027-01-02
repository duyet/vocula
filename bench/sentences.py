"""What every model says, and how often."""

import hashlib
import json

from clips import MANIFEST

SEEDS = (1, 2)

# The same for every model and every speaker. Changing one makes older results incomparable.
# "numbers" has more than one sentence, so the engine sends its first one early.
SENTENCES = {
    "en": {
        "plain": "I left my keys on the kitchen table this morning.",
        "question": "Could you tell me where the nearest pharmacy is, please?",
        "numbers": "The train leaves at 7:45. Two tickets cost 36 dollars, and the trip takes 3 hours.",
        "long": "When the rain finally stopped, we walked along the river to the old market, where a baker "
                "was selling warm bread and strong coffee to anyone who had waited out the storm.",
    },
    # Numbers as words: some models read digits only in English.
    "vi": {
        "plain": "Sáng nay tôi để quên chìa khóa trên bàn bếp.",
        "question": "Anh có thể chỉ giúp tôi hiệu thuốc gần nhất ở đâu không?",
        "numbers": "Chuyến tàu khởi hành lúc bảy giờ bốn mươi lăm phút. Hai vé hết ba trăm sáu mươi nghìn đồng, "
                   "và đi mất ba tiếng.",
        "long": "Khi cơn mưa cuối cùng cũng tạnh, chúng tôi đi dọc bờ sông đến khu chợ cũ, nơi một người thợ "
                "đang bán bánh mì nóng và cà phê đậm cho những ai đã kiên nhẫn chờ qua cơn bão.",
    },
}


def clip_file(clip: dict) -> str:
    return f"{clip['speaker']}-{clip['text_id']}-{clip['seed']}.wav"


def planned(speakers: list[dict]) -> int:
    return sum(len(SENTENCES[s["language"]]) for s in speakers) * len(SEEDS)


def method() -> str:
    """Changes with the speakers, the recordings or the sentences: only results that share it compare."""
    return hashlib.sha256(MANIFEST.read_bytes() + json.dumps([SEEDS, SENTENCES]).encode()).hexdigest()[:8]

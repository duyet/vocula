#!/bin/bash
# Make the pictures in site/shots from the screenshots of a CI run, and write their sizes into the pages.
#
#   site/shots.sh <folder of sizes> <folder of mac>
#
# The first folder has the iPhone and iPad simulators (app/screenshots.sh), the second the Mac app
# (app/screenshots-mac.sh). Needs Python 3 with Pillow. The names stay the same from run to run:
#
#   in site/shots          screen            what it shows
#   iphone-speak-dark      speak-dark        the first screen, in dark mode
#   iphone-playing         playing           a clip being said, its words lighting up
#   iphone-clip, -dark     clip, clip-dark   a finished clip with the Chipmunk effect
#   iphone-teach, -dark    teach, teach-dark the recordings of a voice
#   iphone-read            read              a text to read aloud
#   iphone-voices          voices or menu    the voices ("menu" until 0.1.4)
#   iphone-mac             mac               Settings, Use a Mac: pairing
#   ipad-playing           playing           the same screens on an iPad
#   ipad-clip-dark         clip-dark
#   mac-playing            mac/playing       the Speak page in the Mac window
#   mac-clip-dark          mac/clip-dark
#   mac-teach, -dark       mac/teach, mac/teach-dark   the recordings of a voice
#
# The Mac's Settings are left out on purpose: the picture holds a pairing code.
set -euo pipefail
[[ $# == 2 ]] || { echo "Usage: $0 <folder of sizes> <folder of mac>"; exit 1; }

python3 - "$1" "$2" "$(cd "$(dirname "$0")" && pwd)" <<'PYTHON'
import re
import sys
from pathlib import Path

from PIL import Image, ImageDraw

sizes, mac, site = map(Path, sys.argv[1:])
IPHONE = ["speak-dark", "playing", "clip", "clip-dark", "teach", "teach-dark", "read", "voices", "mac"]
IPAD = ["playing", "clip-dark"]
MAC = ["playing", "clip-dark", "teach", "teach-dark"]
OLD = {"voices": "menu"}


def find(pattern, screen):
    for name in [screen, OLD.get(screen)]:
        found = sorted(sizes.glob(f"{pattern}-{name}.png")) if name else []
        if found:
            return found[-1]
    sys.exit(f"No picture of {screen} for {pattern} in {sizes}")


def longest(filled):
    """The longest run of true values, as (start, end)."""
    best, start = (0, 0), None
    for index, value in enumerate([*filled, False]):
        if value and start is None:
            start = index
        if not value and start is not None:
            best, start = max(best, (start, index), key=lambda run: run[1] - run[0]), None
    return best


def window(picture):
    """The app's window alone. The desktop behind it is black, and darker than the app in dark mode."""
    light = picture.convert("L").point(lambda value: 255 if value > 8 else 0)
    top, bottom = longest([value > 77 for value in light.resize((1, light.height), Image.BOX).getdata()])
    rows = light.crop((0, top, light.width, bottom))
    left, right = longest([value > 77 for value in rows.resize((light.width, 1), Image.BOX).getdata()])
    if bottom - top > 0.97 * light.height or min(bottom - top, right - left) < 300:
        sys.exit("The Mac window was not found: is the desktop behind it still black?")
    first = light.crop((left, top, right, top + 1)).getbbox()
    picture = picture.crop((left + 1, top + 1, right - 1, bottom - 1)).convert("RGBA")
    # Round the corners a little more than macOS did, so that none of the dark edge is left in them.
    radius = (first[0] if first else 0) + 8
    mask = Image.new("L", (picture.width * 4, picture.height * 4))
    ImageDraw.Draw(mask).rounded_rectangle((0, 0, mask.width - 1, mask.height - 1), radius * 4, fill=255)
    picture.putalpha(mask.resize(picture.size, Image.LANCZOS))
    return picture


made = {}


def save(name, picture, width):
    if picture.width > width:
        picture = picture.resize((width, round(picture.height * width / picture.width)), Image.LANCZOS)
    picture.save(site / "shots" / f"{name}.webp", quality=84, method=6)
    made[name] = picture.size


(site / "shots").mkdir(exist_ok=True)
for screen in IPHONE:
    save(f"iphone-{screen}", Image.open(find("iPhone-1[67]-Pro-Max*", screen)).convert("RGB"), 660)
for screen in IPAD:
    save(f"ipad-{screen}", Image.open(find("iPad-Pro-13-inch*", screen)).convert("RGB"), 1100)
for screen in MAC:
    save(f"mac-{screen}", window(Image.open(mac / f"{screen}.png").convert("RGB")), 1800)


def sized(tag):
    width, height = made[tag[2]]
    return f'{tag[1]}{tag[2]}.webp" width="{width}" height="{height}"'


for page in site.glob("*.html"):
    text = page.read_text()
    page.write_text(re.sub(r'(src="shots/)([\w-]+)\.webp" width="\d+" height="\d+"', sized, text))
for name, size in made.items():
    print(name, *size)
PYTHON

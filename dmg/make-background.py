#!/usr/bin/env python3
"""Draws the install steps onto the DMG window's background.

    python3 dmg/make-background.py

Reads the art without words (dmg/art/base.png and base@2x.png) and writes
dmg/background.png and background@2x.png, which make-dmg.sh puts in the DMG.
To change the wording, edit STEPS and run it again, then commit the PNGs.
Needs Pillow (pip3 install pillow) and the Inter font (brew install --cask font-inter).

The window is 660 x 448 points. make-dmg.sh puts Code Cat at x 150 and
Applications at x 510, both at y 262, so keep the steps clear of that row.
"""
import glob, os, sys
from PIL import Image, ImageDraw, ImageFont

HERE = os.path.dirname(os.path.abspath(__file__))

# (number, words, vertical center in points). Both steps share one size and look.
STEPS = [
    ("1", "Drag Code Cat into Applications", 174),
    ("2", "Open Code Cat from your Applications folder", 386),
]
# The cat drawing in the art (left, top, right, bottom in points) and where its top goes,
# so she sits above step 1.
CAT_BOX = (284, 98, 367, 230)
CAT_TOP = 24
SIZE = 21                  # text size in points
INK = (48, 26, 18)         # the dark brown the old title used
PAPER = (217, 131, 101)    # the background's orange, used for the number

def font(weight):
    names = [f"Inter-{weight}.otf", f"Inter-{weight}.ttf", "Inter.ttc", "Inter*.ttf"]
    dirs = ["/usr/share/fonts", "/Library/Fonts", os.path.expanduser("~/Library/Fonts")]
    for d in dirs:
        for n in names:
            hits = sorted(glob.glob(os.path.join(d, "**", n), recursive=True))
            if hits:
                return hits[0]
    sys.exit(f"Inter {weight} not found. Install it: brew install --cask font-inter")

BOLD, SEMI = font("Bold"), font("SemiBold")

def draw(scale):
    im = Image.open(os.path.join(HERE, "art", "base@2x.png" if scale == 2 else "base.png")).convert("RGB")
    box = tuple(v * scale for v in CAT_BOX)
    cat = im.crop(box)
    d = ImageDraw.Draw(im)
    d.rectangle((box[0], box[1], box[2] - 1, box[3] - 1), fill=PAPER)
    im.paste(cat, (box[0], CAT_TOP * scale))
    words_font = ImageFont.truetype(SEMI, SIZE * scale)
    num_font = ImageFont.truetype(BOLD, round(SIZE * 0.8) * scale)
    disc = round(SIZE * 1.3) * scale      # diameter of the number's circle
    gap = round(SIZE * 0.5) * scale       # space between circle and words
    for num, words, cy in STEPS:
        cy *= scale
        w = d.textlength(words, font=words_font)
        left = (im.width - (disc + gap + w)) / 2
        d.ellipse((left, cy - disc / 2, left + disc, cy + disc / 2), fill=INK)
        d.text((left + disc / 2, cy), num, font=num_font, fill=PAPER, anchor="mm")
        d.text((left + disc + gap, cy), words, font=words_font, fill=INK, anchor="lm")
    name = "background@2x.png" if scale == 2 else "background.png"
    im.save(os.path.join(HERE, name), optimize=True)
    print("Wrote", os.path.join("dmg", name))

draw(1)
draw(2)

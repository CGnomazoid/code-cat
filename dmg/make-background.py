#!/usr/bin/env python3
"""Draws the install steps onto the DMG window's background.

    python3 dmg/make-background.py

Reads the brand kit (tools/brand/) and the paw prints in dmg/art/ and writes
dmg/background.png and background@2x.png, which make-dmg.sh puts in the DMG.
To change the wording, edit STEPS and run it again, then commit the PNGs.
Needs Pillow (pip3 install pillow) and a Mac, for its rounded system font.

The window is 660 x 448 points. make-dmg.sh puts Code Cat at x 150 and
Applications at x 510, both at y 262, so keep the steps clear of that row.
"""
import os
from PIL import Image, ImageChops, ImageDraw, ImageFilter, ImageFont

HERE = os.path.dirname(os.path.abspath(__file__))

# (number, words, vertical center in points). Both steps share one size and look.
STEPS = [
    ("1", "Drag Code Cat into Applications", 174),
    ("2", "Open Code Cat from your Applications folder", 386),
]
CAT = (118, 14)            # Astra's height and top, in points. She leaps above step 1, after the pointer.
PAWS = (220, 232, 440, 292) # the paw prints and arrow in the old art (left, top, right, bottom), and the flat color behind them
PAWS_ON = (217, 131, 101)
SIZE = 21                  # text size in points
INK = (32, 22, 15)         # the brand's ink, #20160F
PAPER = (255, 206, 190)    # the brand's pink, #FFCEBE, for the numbers
BRAND = os.path.join(os.path.dirname(HERE), "tools", "brand")

def font(size, weight):
    f = ImageFont.truetype("/System/Library/Fonts/SFNSRounded.ttf", size)
    f.set_variation_by_axes([weight])
    return f

def cutout(name, height):
    im = Image.open(os.path.join(BRAND, name)).convert("RGBA")
    return im.resize((round(im.width * height / im.height), height), Image.LANCZOS)

def draw(scale):
    w, h = 660 * scale, 448 * scale
    back = Image.open(os.path.join(BRAND, "AppIcon.icon", "Assets", "1-background.png")).convert("RGB")
    im = back.resize((w, h), Image.LANCZOS)
    # The paw prints, lifted off the old flat color and inked again.
    old = Image.open(os.path.join(HERE, "art", "base@2x.png" if scale == 2 else "base.png")).convert("RGB")
    box = tuple(v * scale for v in PAWS)
    paws = ImageChops.difference(old.crop(box), Image.new("RGB", (box[2] - box[0], box[3] - box[1]), PAWS_ON)).convert("L")
    top = max(1, paws.getextrema()[1])
    im.paste(INK, box[:2], paws.point(lambda v: min(205, v * 205 // top)))
    # Astra and the pointer, placed as they are in the icon.
    cat, tall = cutout("astra-leaping.png", CAT[0] * scale), CAT[0] * scale
    left, up = (w - round(tall * 1.18)) // 2, CAT[1] * scale
    shade = Image.new("L", im.size)
    shade.paste(cat.getchannel("A").point(lambda a: a // 3), (left + 2 * scale, up + 5 * scale))
    im.paste(INK, (0, 0), shade.filter(ImageFilter.GaussianBlur(5 * scale)))
    im.paste(cat, (left, up), cat)
    arrow = cutout("cursor-speed-lines.png", round(tall * 0.2))
    im.paste(arrow, (left + round(tall * 0.92), up + round(tall * 0.1)), arrow)
    d = ImageDraw.Draw(im)
    words_font, num_font = font(SIZE * scale, 600), font(round(SIZE * 0.8) * scale, 700)
    disc = round(SIZE * 1.3) * scale      # diameter of the number's circle
    gap = round(SIZE * 0.5) * scale       # space between circle and words
    for num, words, cy in STEPS:
        cy *= scale
        wide = d.textlength(words, font=words_font)
        left = (im.width - (disc + gap + wide)) / 2
        d.ellipse((left, cy - disc / 2, left + disc, cy + disc / 2), fill=INK)
        d.text((left + disc / 2, cy), num, font=num_font, fill=PAPER, anchor="mm")
        d.text((left + disc + gap, cy), words, font=words_font, fill=INK, anchor="lm")
    name = "background@2x.png" if scale == 2 else "background.png"
    im.save(os.path.join(HERE, name), optimize=True)
    print("Wrote", os.path.join("dmg", name))

draw(1)
draw(2)

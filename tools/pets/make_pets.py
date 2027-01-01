#!/usr/bin/env python3
"""Draws Code Cat's extra pets and packs each one as a .codepet file.

    python3 tools/pets/make_pets.py            # every pet
    python3 tools/pets/make_pets.py maple pip  # just these

Writes:
    pets/<Name>.codepet           the pet, ready to double-click into Code Cat
    docs/pets/<id>.png            one sitting frame, for the website
    docs/pets/<id>-<move>.png     each animation as a strip of 192 x 208 frames, like docs/site/astra-idle.png
    docs/pets/pets.json           names, genders, one line about each, and the strips' frame counts and speeds, for the website
    .build/pet-contact-sheet.png  every pet's whole sheet beside Astra's, to look over (not kept in git)

Needs pycairo and Pillow. On a Mac: brew install cairo pkg-config && pip3 install pycairo pillow
The drawings are code, so a pet changes by changing critters.py and running this again.
"""
import io
import json
import os
import sys
import zipfile

import cairo
from PIL import Image

import moves
from critters import ALL
from draw import CH, CW

HERE = os.path.dirname(os.path.abspath(__file__))
REPO = os.path.abspath(os.path.join(HERE, "..", ".."))
ROWS = 12   # the twelfth is being carried
# Names and speeds of the rows, as in Sources/Sprites.swift
MOVES = ["idle", "run-right", "run-left", "wave", "jump", "sad", "waiting", "paw", "curious"]
FRAME_TIME = [0.11, 0.08, 0.08, 0.15, 0.10, 0.15, 0.16, 0.16, 0.17]


def cell(pet, pose, mirror=False):
    s = cairo.ImageSurface(cairo.FORMAT_ARGB32, CW, CH)
    c = cairo.Context(s)
    c.set_antialias(cairo.ANTIALIAS_BEST)
    if mirror:
        c.translate(CW, 0)
        c.scale(-1, 1)
    {"side": pet.side, "carried": pet.carried}.get(pose.view, pet.front)(c, pose)
    s.flush()
    return to_pil(s)


def to_pil(s):
    """Cairo keeps premultiplied BGRA; Pillow wants straight RGBA."""
    im = Image.frombuffer("RGBA", (s.get_width(), s.get_height()), bytes(s.get_data()), "raw", "BGRa", s.get_stride(), 1)
    return im.copy()


def sheet(pet):
    out = Image.new("RGBA", (CW * 8, CH * ROWS), (0, 0, 0, 0))
    strips = {}
    rows = moves.rows()
    for r in range(ROWS):
        poses = rows[1] if r == 2 else rows[r]
        frames = [cell(pet, p, mirror=(r == 2)) for p in poses]
        for i, f in enumerate(frames):
            out.alpha_composite(f, (i * CW, r * CH))
        if r < len(MOVES):
            strips[MOVES[r]] = frames
    return out, strips


def check(im):
    """The same checks Code Cat makes when it opens a sheet, so a mistake shows up here first."""
    w, h = im.size
    assert (w, h) == (1536, 2496), (w, h)
    a = im.getchannel("A").load()
    solid = 0
    counts = []
    for r in range(ROWS):
        filled = []
        for col in range(8):
            n = sum(1 for y in range(r * 208, (r + 1) * 208, 4) for x in range(col * 192, (col + 1) * 192, 4) if a[x, y] > 20)
            solid += n
            filled.append(n > 20)
        last = max([i for i, f in enumerate(filled) if f], default=-1)
        assert all(filled[:last + 1]), f"row {r} has a gap"
        counts.append(last + 1)
    assert counts[0] > 0
    assert solid < 0.8 * ROWS * 8 * 48 * 52
    # nothing should touch a cell's edge, or it would be cut off
    for r in range(ROWS):
        for col in range(counts[r]):
            box = im.crop((col * 192, r * 208, col * 192 + 192, r * 208 + 208)).getchannel("A").point(lambda v: 255 if v > 8 else 0).getbbox()
            assert box and box[0] > 0 and box[1] > 0 and box[2] < 192 and box[3] < 208, f"row {r} frame {col} touches the edge: {box}"
    return counts


def thoughts(pet):
    path = os.path.join(HERE, "thoughts", f"{pet.id}.txt")
    return open(path, encoding="utf-8").read() if os.path.exists(path) else None


# What each pet is, for when you talk to it (pet.json "species" and "description").
KINDS = {
    "Maple": {"species": "fox", "description": "a quick, curious little red fox"},
    "Sprocket": {"species": "robot", "description": "a cheerful little robot who loves tidy code"},
    "Pinch": {"species": "crab", "description": "a coral crab who walks sideways and waves his claws"},
    "Mochi": {"species": "axolotl", "description": "a smiley pink axolotl who's always calm"},
    "Pip": {"species": "duckling", "description": "a fluffy yellow duckling, small and brave"},
}


def codepet(pet, png, text):
    """The same layout Code Cat writes when someone shares a pet: one folder with pet.json, the sheet and its thoughts."""
    d = pet.name
    card = {"displayName": pet.name, "spritesheetPath": "spritesheet.png", "gender": pet.gender}
    card.update(KINDS.get(pet.name, {}))
    if text:
        card["thoughtsPath"] = "thoughts.txt"
    how = (f"{pet.name} is a pet for Code Cat, a free Mac app: https://github.com/CGnomazoid/code-cat\n\n"
           f"To add it, double-click the .codepet file. Or right-click your pet, open Choose Pet > Add Pet…, and pick the file or this folder.\n")
    files = [(f"{d}/pet.json", json.dumps(card, indent=2, sort_keys=True).encode()), (f"{d}/spritesheet.png", png),
             (f"{d}/How to add this pet.txt", how.encode())]
    if text:
        files.append((f"{d}/thoughts.txt", text.encode()))
    buf = io.BytesIO()
    with zipfile.ZipFile(buf, "w", zipfile.ZIP_STORED) as z:
        for name, data in files:
            info = zipfile.ZipInfo(name, date_time=(1980, 1, 1, 0, 0, 0))
            info.flag_bits |= 0x800
            info.external_attr = 0o644 << 16
            z.writestr(info, data)
    return buf.getvalue()


def png_bytes(im):
    b = io.BytesIO()
    im.save(b, "PNG", optimize=True)
    return b.getvalue()


def main(names):
    pets = [p for p in ALL if not names or p.id in names]
    os.makedirs(os.path.join(REPO, "pets"), exist_ok=True)
    docs = os.path.join(REPO, "docs", "pets")
    os.makedirs(docs, exist_ok=True)
    listing_path = os.path.join(docs, "pets.json")
    listing = json.load(open(listing_path)) if os.path.exists(listing_path) else {}
    sheets = {}
    for pet in pets:
        im, strips = sheet(pet)
        counts = check(im)
        png = png_bytes(im)
        text = thoughts(pet)
        if text:
            from check_thoughts import check_text
            check_text(text, pet.name)
        with open(os.path.join(REPO, "pets", f"{pet.name}.codepet"), "wb") as f:
            f.write(codepet(pet, png, text))
        strips["idle"][0].save(os.path.join(docs, f"{pet.id}.png"), optimize=True)
        info = {}
        for k, frames in strips.items():
            strip = Image.new("RGBA", (CW * len(frames), CH), (0, 0, 0, 0))
            for i, f in enumerate(frames):
                strip.alpha_composite(f, (i * CW, 0))
            strip.save(os.path.join(docs, f"{pet.id}-{k}.png"), optimize=True)
            info[k] = {"strip": f"pets/{pet.id}-{k}.png", "frames": len(frames), "seconds": FRAME_TIME[MOVES.index(k)]}
        # Paths are from docs/, the website's own folder. The download is the file on main, once it's merged there.
        listing[pet.id] = {"name": pet.name, "gender": pet.gender, "about": pet.about, "picture": f"pets/{pet.id}.png",
                           "download": f"https://github.com/CGnomazoid/code-cat/raw/main/pets/{pet.name}.codepet",
                           "frame": [CW, CH], "moves": info}
        sheets[pet.id] = im
        print(f"{pet.name}: rows {counts}, {len(png) // 1024} KB")
    order = [p.id for p in ALL if p.id in listing]
    with open(listing_path, "w") as f:
        json.dump({k: listing[k] for k in order}, f, indent=2)
        f.write("\n")
    if len(pets) == len(ALL):
        os.makedirs(os.path.join(REPO, ".build"), exist_ok=True)
        contact(sheets, os.path.join(REPO, ".build", "pet-contact-sheet.png"))


def contact(sheets, path):
    """Every pet's sheet at half size, on a soft background, with Astra first for comparison."""
    astra = Image.open(os.path.join(REPO, "Resources", "spritesheet.png")).convert("RGBA")
    ims = [astra] + list(sheets.values())
    w, h = 768, 1248
    out = Image.new("RGBA", (w * len(ims) + 20 * (len(ims) + 1), h + 40), (246, 236, 224, 255))
    for i, im in enumerate(ims):
        out.alpha_composite(im.resize((w, im.height // 2), Image.LANCZOS), (20 + i * (w + 20), 20))
    out.convert("RGB").save(path, optimize=True)


if __name__ == "__main__":
    sys.path.insert(0, HERE)
    main(sys.argv[1:])

# Builds docs/site/astra.webp, the frames the website demo uses: 8 columns of 192x208 cells.
# Run from anywhere: python3 tools/make-site-atlas.py . (needs Pillow and numpy)
import sys, numpy as np
from PIL import Image
R = sys.argv[1]
W, H = 192, 208
sheet = Image.open(f"{R}/Resources/spritesheet.png").convert("RGBA")
mom = Image.open(f"{R}/Resources/moments.png").convert("RGBA")
pet = Image.open(f"{R}/Resources/petting.png").convert("RGBA")
def cells(img, row, n=8, start=0):
    return [img.crop(((start+c)*W, row*H, (start+c+1)*W, (row+1)*H)) for c in range(n)]

# Head bob, ported from Sprites.bob in Sources/Music.swift (usual size, eyes open), 16 steps over two beats.
idle0 = np.asarray(cells(sheet, 0, 1)[0]).astype(np.float64)
a = np.asarray(cells(sheet, 0, 1)[0].resize((96, 104)))[:, :, 3]
rows = [y for y in range(104) if (a[y] > 100).any()]
top, last = rows[0], rows[-1]
chin = top + (last - top) * 45 // 100
cols = [x for x in range(96) if (a[top:chin+1, x] > 100).any()]
l, r = cols[0], cols[-1]
head_minY = (104 - chin) / 104; head_midX = (l + (r - l + 1) / 2) / 96
def bob(step, steps=32, size=1.0):
    phase = step / steps * 2
    lean = np.cos(np.pi * phase); land = ((1 + np.cos(2 * np.pi * phase)) / 2) ** 2
    neck = (1 - head_minY) * H; x0 = head_midX * W; soft = H * 0.16
    ys, xs = np.mgrid[0:H, 0:W].astype(np.float64)
    up = np.clip((neck + soft * 0.6 - ys) / soft, 0, 1); much = up * up * (3 - 2 * up)
    ang = lean * 0.1 * size * much; s, c = np.sin(ang), np.cos(ang); dip = land * 0.024 * size * H * much
    dx = xs - x0; dy = ys - dip - neck
    sx = x0 + dx * c + dy * s; sy = neck - dx * s + dy * c
    ix = np.floor(sx).astype(int); iy = np.floor(sy).astype(int)
    ok = (ix >= 0) & (iy >= 0) & (ix + 1 < W) & (iy + 1 < H)
    ix = np.clip(ix, 0, W - 2); iy = np.clip(iy, 0, H - 2)
    fx = (sx - ix)[..., None]; fy = (sy - iy)[..., None]
    src = idle0
    tp = src[iy, ix] * (1 - fx) + src[iy, ix + 1] * fx
    lo = src[iy + 1, ix] * (1 - fx) + src[iy + 1, ix + 1] * fx
    out = tp * (1 - fy) + lo * fy
    out[~ok] = 0
    return Image.fromarray(np.clip(out + .5, 0, 255).astype(np.uint8), "RGBA")
bobs = [bob(i * 2) for i in range(16)]

# Rows of the atlas, in the order the page's script names them.
layout = [
    ("idle", cells(sheet, 0, 7)), ("wave", cells(sheet, 3, 4)), ("jump", cells(sheet, 4, 5)), ("sad", cells(sheet, 5, 8)),
    ("runR", cells(sheet, 1)), ("runL", cells(sheet, 2)), ("lick", cells(mom, 0)), ("yawn", cells(mom, 1)), ("sleep", cells(mom, 2)),
    ("petHead", cells(pet, 0)), ("petChinBack", cells(mom, 3)), ("bob", bobs[:8]), ("bob2", bobs[8:]), ("gaze", cells(sheet, 9)), ("gaze2", cells(sheet, 10)),
]
atlas = Image.new("RGBA", (8 * W, len(layout) * H))
for i, (name, fr) in enumerate(layout):
    for j, f in enumerate(fr):
        atlas.paste(f, (j * W, i * H))
    print(i, name, len(fr))
atlas.save(f"{R}/docs/site/astra.webp", "WEBP", quality=88, method=6)


# The other pets: the same 15 rows, so the demo can swap the picture. They have no extra art, so rows stand in
# the way the app does it: petting shows them with eyes closed, naps use their waiting row, and the bob is drawn
# from their sitting picture like any pet's.
import json, os
pets = json.load(open(f"{R}/docs/pets/pets.json"))
os.makedirs(f"{R}/docs/site/pets", exist_ok=True)
for pid, p in pets.items():
    def strip(move):
        m = p["moves"][move]; im = Image.open(f"{R}/docs/{m['strip']}").convert("RGBA")
        return [im.crop((i * W, 0, (i + 1) * W, H)) for i in range(m["frames"])]
    def eight(fr):  # stretch a shorter row across eight cells
        return [fr[i * len(fr) // 8] for i in range(8)]
    idle = strip("idle")
    idle0 = np.asarray(idle[0]).astype(np.float64)
    a = np.asarray(idle[0].resize((96, 104)))[:, :, 3]
    rows = [y for y in range(104) if (a[y] > 100).any()]
    top, last = rows[0], rows[-1]
    chin = top + (last - top) * 45 // 100
    cols = [x for x in range(96) if (a[top:chin+1, x] > 100).any()]
    l, r = cols[0], cols[-1]
    head_minY = (104 - chin) / 104; head_midX = (l + (r - l + 1) / 2) / 96
    pb = [bob(i * 2) for i in range(16)]
    shut = idle[min(2, len(idle) - 1)]
    layout = [idle, strip("wave"), strip("jump"), strip("sad"), strip("run-right"), strip("run-left"),
              eight(strip("paw")), eight(strip("curious")), eight(strip("waiting")), [shut] * 8, [shut] * 8,
              pb[:8], pb[8:], [idle[0]] * 8, [idle[0]] * 8]
    atlas = Image.new("RGBA", (8 * W, len(layout) * H))
    for i, fr in enumerate(layout):
        for j, f in enumerate(fr): atlas.paste(f, (j * W, i * H))
    atlas.save(f"{R}/docs/site/pets/{pid}.webp", "WEBP", quality=88, method=6)
    print(pid)

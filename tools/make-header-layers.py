#!/usr/bin/env python3
"""Splits the website's header art into layers, so docs/site/header.js and style.css can move them on their own.

    python3 tools/make-header-layers.py

Reads the flat art in tools/brand/header/ and the cut-out Astra in tools/brand/, and writes into docs/site/:
  header-*-back.webp     just the colors, with the windows, Astra and the pointer painted out
  header-*-windows.webp  the windows where they belong; style.css shows one rectangle of it per window
  leap-body.webp, leap-tail.webp
The window rectangles here (left, top, right, bottom, in pixels of the flat art) are the same ones style.css uses.
Needs Pillow and numpy.
"""
import os
from concurrent.futures import ProcessPoolExecutor
import numpy as np
from PIL import Image, ImageDraw, ImageFilter

R = os.path.dirname(os.path.dirname(os.path.abspath(__file__)))
SRC, OUT = os.path.join(R, "tools", "brand"), os.path.join(R, "docs", "site")
ART = {
    "desktop": dict(windows=[(70, 466, 590, 814), (284, 1030, 756, 1350), (2290, 380, 2830, 740), (2112, 996, 2810, 1384)], main=(960, 1262, 1990, 1500),
                    actors=[(890, 465, 1770, 1330), (1580, 505, 2010, 800)], lights=[(1029, 1309), (1085, 1309), (1141, 1309)], r=22, shade=(1000, 1262, 1420, 1328)),
    "mobile": dict(windows=[(0, 785, 300, 1015), (990, 1210, 1290, 1450)], main=(222, 1591, 1110, 1900),
                   actors=[(155, 870, 950, 1660), (835, 925, 1140, 1160)], lights=[(284, 1632), (334, 1632), (384, 1632)], r=19, shade=(256, 1591, 630, 1651)),
}


def paint_out(art, boxes, small):
    """The background colors under `boxes`: a smooth curve fitted to everything else, plus what's left over spread inward."""
    W, H = art.size
    w, h = small, round(small * H / W)
    a = np.asarray(art.resize((w, h), Image.BOX), float)
    known = np.ones((h, w), bool)
    for x0, y0, x1, y1 in boxes:
        known[max(0, int(y0 * h / H)):int(np.ceil(y1 * h / H)), max(0, int(x0 * w / W)):int(np.ceil(x1 * w / W))] = False
    y, x = np.mgrid[-1:1:h * 1j, -1:1:w * 1j]
    terms = np.stack([x ** i * y ** j for i in range(7) for j in range(7 - i)], -1)
    fit = terms @ np.linalg.lstsq(terms[known], a[known], rcond=None)[0]
    left = np.where(known[..., None], a - fit, 0)
    for _ in range(4000):
        p = np.pad(left, ((1, 1), (1, 1), (0, 0)), "edge")
        left = np.where(known[..., None], left, (p[:-2, 1:-1] + p[2:, 1:-1] + p[1:-1, :-2] + p[1:-1, 2:]) / 4)
    return Image.fromarray(np.clip(fit + left + .5, 0, 255).astype("uint8")).filter(ImageFilter.GaussianBlur(small / 180))


def lift_shadow(art, m, box, lights, r):
    """Takes the paws' shadow off the main window's title bar: each row gets its color from the clean part to the right."""
    a = np.asarray(art, float).copy()
    x0, y0, x1, y1 = box
    clean = a[y0:y1, x1:x1 + 60].mean(1)                      # each row's color past the shadow
    under = a[y1 + 3:y1 + 15].mean(0)                        # how the bar's color drifts from left to right
    drift = under[x0:x1] - under[x1:x1 + 60].mean(0)
    drift = np.asarray([np.convolve(np.pad(c, 30, "edge"), np.ones(61) / 61, "valid") for c in drift.T]).T
    new = clean[:, None] + drift[None]
    yy, xx = np.mgrid[y0:y1, x0:x1]
    keep = np.zeros(xx.shape, bool)
    for cx, cy in lights:
        keep |= (xx - cx) ** 2 + (yy - cy) ** 2 < r ** 2
    a[y0:y1, x0:x1] = np.where(keep[..., None], a[y0:y1, x0:x1], new)
    return Image.fromarray(np.clip(a, 0, 255).astype("uint8"))


def layers(shape, look):
    d = ART[shape]
    art = Image.open(f"{SRC}/header/header-{shape}{look}.webp").convert("RGB")
    pad = lambda b, n: (b[0] - n, b[1] - n, b[2] + n, b[3] + n * 1.6)
    back = paint_out(art, [pad(b, 36) for b in d["windows"] + [d["main"]]] + d["actors"], 480)
    back.resize((960, round(960 * art.height / art.width)), Image.BICUBIC).save(f"{OUT}/header-{shape}{look}-back.webp", quality=88, method=6)
    flat = back.resize(art.size, Image.BICUBIC)
    art = lift_shadow(art, d["main"], d["shade"], d["lights"], d["r"])
    for b in d["windows"] + [d["main"]]:
        flat.paste(art.crop(b), b[:2])
    flat.save(f"{OUT}/header-{shape}{look}-windows.webp", quality=84, method=6)


def astra():
    """Her tail comes off along the outline of her back, so it can swing from there. Both pieces keep the outline."""
    cat = Image.open(f"{SRC}/astra-leaping.png").convert("RGBA")
    def piece(points, inside):
        cut = Image.new("L", cat.size, 0 if inside else 255)
        ImageDraw.Draw(cut).polygon(points, fill=255 if inside else 0)
        out = cat.copy()
        out.putalpha(Image.fromarray(np.minimum(np.asarray(cat.getchannel("A")), np.asarray(cut.filter(ImageFilter.GaussianBlur(1))))))
        return out
    edge = [(352, 742), (326, 790), (300, 850), (284, 925)]   # down the outline of her back
    tail = piece([(-5, 420), (300, 420), (300, 700)] + [(x + 12, y) for x, y in edge] + [(200, 940), (-5, 940)], True)
    body = piece([(-5, 420), (300, 420), (300, 700)] + [(x - 12, y) for x, y in edge] + [(200, 940), (-5, 940)], False)
    for name, im in (("body", body), ("tail", tail)):
        im.resize((1000, round(1000 * im.height / im.width)), Image.LANCZOS).save(f"{OUT}/leap-{name}.webp", quality=84, method=6)


if __name__ == "__main__":
    with ProcessPoolExecutor(4) as pool:
        list(pool.map(layers, *zip(*[(s, l) for s in ART for l in ("", "-dark")])))
    astra()

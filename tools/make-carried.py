# Builds Resources/carried.png (one row of 8 cells) and Resources/scruff-hand.png from Astra's own art.
# carried.png: she hangs by the scruff, without the hand, which the app draws on top. Frame 1 is the surprise of
# being lifted, 2 to 7 sway in a loop, 8 stretches her legs toward the floor, already let go. The scruff is at SCRUFF in every cell.
# Run from anywhere: python3 tools/make-carried.py   (needs Pillow and numpy)
import math, os
import numpy as np
from PIL import Image, ImageDraw, ImageFilter

R = os.path.join(os.path.dirname(os.path.abspath(__file__)), "..", "Resources")
Z = 4                       # worked out at four times the size, so turning a part doesn't blur it
SCRUFF = (96, 90)           # where the hand holds her, from the cell's top left. Same as Sprites.scruff and the prompts
NECK = (99, 116)            # the same spot on the running frame
TAIL = (50, 116)

sheet = Image.open(f"{R}/spritesheet.png").convert("RGBA")
moments = Image.open(f"{R}/moments.png").convert("RGBA")
mask = Image.open(f"{R}/hand-mask.png").convert("L")
cell = lambda s, r, c: s.crop((c * 192, r * 208, c * 192 + 192, r * 208 + 208))
big = lambda im: im.resize((192 * Z, 208 * Z), Image.LANCZOS)


def poly(points):
    m = Image.new("L", (192 * Z, 208 * Z), 0)
    ImageDraw.Draw(m).polygon([(x * Z, y * Z) for x, y in points], fill=255)
    return m.filter(ImageFilter.GaussianBlur(1.2))


def keep(im, m):
    a = np.array(im); a[..., 3] = (a[..., 3].astype(float) * np.array(m) / 255).astype(np.uint8)
    return Image.fromarray(a)


# The outside of her head, along the middle of its outline, on run frame 8.
HEAD = [(84, 70), (86, 84), (89, 93), (92.5, 97), (91, 104), (92.5, 111), (96, 118), (102, 125), (110, 130), (120, 132.5), (131, 134.5), (140, 135),
        (152, 133), (164, 126), (175, 116), (185, 100), (170, 70), (150, 30), (84, 30)]
EAR_EDGE = [(76, 30), (100, 30), (100, 104), (84, 104), (76, 99)]   # the ear's outline belongs to the head, not her back
OFF_TAIL = [(0, 30), (75, 30), (75, 90), (52, 108), (50.5, 111), (41, 122.5), (30, 126), (0, 120)]


W, H = 192 * Z, 208 * Z
PAD = 60 * Z                # room around a part while it turns


def roomy(im):
    o = Image.new("RGBA", (W + 2 * PAD, H + 2 * PAD), (0, 0, 0, 0))
    o.paste(im, (PAD, PAD))
    return o


def turn(im, degrees, about, to=None):
    """Counterclockwise on screen, about a point, which then moves to `to`."""
    to = to or about
    d = tuple((t - a) * Z for a, t in zip(about, to))
    return im.rotate(degrees, Image.BICUBIC, center=(about[0] * Z + PAD, about[1] * Z + PAD), translate=d)


run = big(cell(sheet, 1, 7))
head = roomy(keep(run, poly(HEAD)))
rest = np.array(run)
rest[..., 3] = (rest[..., 3].astype(float) * (1 - np.array(poly(HEAD)) / 255) * (1 - np.array(poly(EAR_EDGE)) / 255) * (1 - np.array(poly(OFF_TAIL)) / 255)).astype(np.uint8)
body = roomy(Image.fromarray(rest))
tail = roomy(keep(run, poly(OFF_TAIL)))

FUR, LINE = (139, 113, 98, 255), (52, 33, 27, 255)


def tuft():
    """The loose skin of her neck, pulled up a little into the pinch."""
    im = Image.new("RGBA", body.size, (0, 0, 0, 0))
    d = ImageDraw.Draw(im)
    x, y = SCRUFF
    side = [(-19, 19), (-20, 6), (-20, -6), (-17, -13), (-9, -14), (0, -9), (7, 0), (14, 12), (20, 26)]
    pts = []
    for i in range(len(side) - 1):   # a smooth line through them
        p = [side[max(i - 1, 0)], side[i], side[i + 1], side[min(i + 2, len(side) - 1)]]
        for k in range(12):
            t = k / 12
            pts.append(tuple((0.5 * (2 * p[1][n] + (p[2][n] - p[0][n]) * t + (2 * p[0][n] - 5 * p[1][n] + 4 * p[2][n] - p[3][n]) * t * t
                                     + (3 * p[1][n] - p[0][n] - 3 * p[2][n] + p[3][n]) * t ** 3) + (x, y)[n]) * Z + PAD for n in (0, 1)))
    d.polygon(pts, fill=FUR)
    for a, b in (((-8, 2), (-11, 13)), ((-1, 3), (-1, 14))):   # creases
        d.line([((x + a[0]) * Z + PAD, (y + a[1]) * Z + PAD), ((x + b[0]) * Z + PAD, (y + b[1]) * Z + PAD)], fill=(84, 62, 52, 255), width=5)
    d.line(pts, fill=LINE, width=int(2.4 * Z), joint="curve")
    a = np.array(im)            # fades into the fur of her back
    fade = np.clip(((y + 17) * Z + PAD - np.arange(a.shape[0])) / (9 * Z), 0, 1)
    a[..., 3] = (a[..., 3] * fade[:, None]).astype(np.uint8)
    return Image.fromarray(a)


def hang(body_turn, tail_turn, head_turn, held=True):
    out = Image.new("RGBA", body.size, (0, 0, 0, 0))
    out.alpha_composite(turn(turn(tail, tail_turn, TAIL, (TAIL[0] + 8, TAIL[1] + 5)), body_turn, NECK, SCRUFF))
    out.alpha_composite(turn(body, body_turn, NECK, SCRUFF))
    if held: out.alpha_composite(tuft())
    out.alpha_composite(turn(head, head_turn, NECK, SCRUFF))
    return out.crop((PAD, PAD, PAD + W, PAD + H))


def hand():
    """The hand that scratches her chin, cut out with a clean outline of its own."""
    f = big(cell(moments, 3, 0))
    m = mask.crop((0, 4 * 208, 192, 5 * 208)).resize((W, H), Image.LANCZOS).filter(ImageFilter.GaussianBlur(4)).point(lambda v: 255 if v > 127 else 0)
    wide = m.filter(ImageFilter.MaxFilter(2 * 7 + 1)).filter(ImageFilter.GaussianBlur(3)).point(lambda v: 255 if v > 127 else 0)
    a, soft = np.array(f).astype(float), np.array(m.filter(ImageFilter.GaussianBlur(1.5)))[..., None] / 255
    out = np.zeros_like(a)
    out[..., :3] = a[..., :3] * soft + np.array(LINE[:3]) * (1 - soft)
    out[..., 3] = np.array(wide.filter(ImageFilter.GaussianBlur(1.2)))
    return roomy(Image.fromarray(out.astype(np.uint8)))


if __name__ == "__main__":
    wave = [math.sin(i / 6 * math.tau) for i in range(6)]
    lag = [math.sin(i / 6 * math.tau - 1.1) for i in range(6)]
    poses = [(32, 84, 2)] + [(68 + 3 * w, 98 + 9 * l, 1.5 * w) for w, l in zip(wave, lag)] + [(36, 92, -3, False)]
    row = Image.new("RGBA", (192 * 8, 208), (0, 0, 0, 0))
    for i, p in enumerate(poses):
        f = hang(*p).resize((192, 208), Image.LANCZOS)
        b = f.getchannel("A").point(lambda v: 255 if v > 8 else 0).getbbox()
        assert b[0] > 1 and b[1] > 1 and b[2] < 191 and b[3] < 207, f"frame {i + 1} touches the edge: {b}"
        row.paste(f, (i * 192, 0))
    row.save(f"{R}/carried.png", optimize=True)
    h = turn(hand(), 172, (110, 117), (SCRUFF[0] - 3, SCRUFF[1] - 1)).crop((PAD, PAD, PAD + W, PAD + H)).resize((192, 208), Image.LANCZOS)
    h.save(f"{R}/scruff-hand.png", optimize=True)

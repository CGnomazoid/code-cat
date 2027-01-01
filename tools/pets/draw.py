"""Shared drawing helpers and the pose every pet is drawn from.

Every pet is drawn with vector shapes into one 192 x 208 cell, the same cell size as Astra's sheet.
The origin of a pet's drawing is the middle of the ground line, and up is negative y.
"""
import math
from dataclasses import dataclass, replace

import cairo

CW, CH = 192, 208
GROUND = 201
LW = 3.0      # outline, like Astra's
THIN = 2.0    # lines inside a shape
TAU = math.tau


def hexc(h):
    h = h.lstrip("#")
    return tuple(int(h[i:i + 2], 16) / 255 for i in (0, 2, 4))


def mix(a, b, t):
    return tuple(x + (y - x) * t for x, y in zip(a, b))


def darker(c, t):
    return mix(c, (0, 0, 0), t)


def lighter(c, t):
    return mix(c, (1, 1, 1), t)


@dataclass
class Pose:
    view: str = "front"   # "front" sitting and facing you, or "side" moving right
    dx: float = 0         # the whole pet, from its usual place
    dy: float = 0
    sx: float = 1         # squash and stretch, from the ground
    sy: float = 1
    rot: float = 0        # whole pet, degrees, about the ground
    hx: float = 0         # head, from its usual place
    hy: float = 0
    tilt: float = 0       # head, degrees
    hs: float = 1         # head size
    tx: float = 0         # head turned: -1 left .. 1 right
    ty: float = 0         # head turned: -1 up .. 1 down
    eyes: str = "open"    # open, half, closed, happy, sad, wide, focus
    px: float = 0         # where the eyes look, -1 .. 1
    py: float = 0
    mouth: str = "smile"  # smile, open, flat, frown, o, grin
    droop: float = 0      # ears, antennae, stalks or gills: 0 up, 1 down
    armL: float = 0       # 0 down, 1 straight up
    armR: float = 0
    waveR: float = 0      # extra turn of the raised hand, -1 .. 1
    paw: float = 0        # reaching out to bat, 0 .. 1
    clap: float = 0       # hands together in front, 0 .. 1
    phase: float = 0      # where in the run, radians
    tail: float = 0       # swish, -1 .. 1
    tuck: float = 0       # feet pulled up in the air
    blush: float = 0.55
    sparkle: bool = False
    tear: bool = False
    sniff: float = 0      # nose twitch
    extra: float = 0      # each pet's own little thing
    hang: float = 0       # carried: how far the body hangs, 0 level .. 1 straight down
    sway: float = 0       # carried: swinging gently, degrees
    fold: float = 1       # carried: the loose skin in the hand, 0 once it has let go

    def but(self, **k):
        return replace(self, **k)


# ---------- paths ----------

def ell(c, x, y, rx, ry, rot=0):
    c.save()
    c.translate(x, y)
    c.rotate(math.radians(rot))
    c.scale(max(rx, 0.01), max(ry, 0.01))
    c.arc(0, 0, 1, 0, TAU)
    c.restore()


def rrect(c, x, y, w, h, r):
    r = min(r, w / 2, h / 2)
    c.new_sub_path()
    c.arc(x + w - r, y + r, r, -math.pi / 2, 0)
    c.arc(x + w - r, y + h - r, r, 0, math.pi / 2)
    c.arc(x + r, y + h - r, r, math.pi / 2, math.pi)
    c.arc(x + r, y + r, r, math.pi, 1.5 * math.pi)
    c.close_path()


def capsule(c, ax, ay, bx, by, r, rb=None):
    rb = r if rb is None else rb
    a = math.atan2(by - ay, bx - ax)
    c.new_sub_path()
    c.arc(bx, by, rb, a - math.pi / 2, a + math.pi / 2)
    c.arc(ax, ay, r, a + math.pi / 2, a + 3 * math.pi / 2)
    c.close_path()


def smooth(c, pts, closed=True, t=1 / 6):
    """A smooth curve through the points."""
    n = len(pts)
    c.move_to(*pts[0])
    last = n if closed else n - 1
    for i in range(last):
        p0 = pts[(i - 1) % n] if (closed or i > 0) else pts[i]
        p1 = pts[i]
        p2 = pts[(i + 1) % n]
        p3 = pts[(i + 2) % n] if (closed or i + 2 < n) else p2
        c.curve_to(p1[0] + (p2[0] - p0[0]) * t, p1[1] + (p2[1] - p0[1]) * t,
                   p2[0] - (p3[0] - p1[0]) * t, p2[1] - (p3[1] - p1[1]) * t, p2[0], p2[1])
    if closed:
        c.close_path()


def poly(c, pts):
    c.move_to(*pts[0])
    for p in pts[1:]:
        c.line_to(*p)
    c.close_path()


def rot(p, deg, about=(0, 0)):
    a = math.radians(deg)
    x, y = p[0] - about[0], p[1] - about[1]
    return (about[0] + x * math.cos(a) - y * math.sin(a), about[1] + x * math.sin(a) + y * math.cos(a))


# ---------- paint ----------

def paint(c, fill, line=None, lw=LW, shade=0.13, alpha=1.0):
    """Fills the path, a little lighter at the top and darker at the bottom, then outlines it."""
    x1, y1, x2, y2 = c.fill_extents()
    if shade and y2 > y1 + 1:
        g = cairo.LinearGradient(0, y1, 0, y2)
        g.add_color_stop_rgba(0, *lighter(fill, shade * 0.6), alpha)
        g.add_color_stop_rgba(1, *darker(fill, shade), alpha)
        c.set_source(g)
    else:
        c.set_source_rgba(*fill, alpha)
    if line:
        c.fill_preserve()
        c.set_source_rgb(*line)
        c.set_line_width(lw)
        c.set_line_join(cairo.LINE_JOIN_ROUND)
        c.set_line_cap(cairo.LINE_CAP_ROUND)
        c.stroke()
    else:
        c.fill()


def stroke(c, color, lw=THIN, alpha=1.0):
    c.set_source_rgba(*color, alpha)
    c.set_line_width(lw)
    c.set_line_join(cairo.LINE_JOIN_ROUND)
    c.set_line_cap(cairo.LINE_CAP_ROUND)
    c.stroke()


def line(c, pts, color, lw=THIN, alpha=1.0, curve=False):
    if curve and len(pts) > 2:
        smooth(c, pts, closed=False)
    else:
        c.move_to(*pts[0])
        for p in pts[1:]:
            c.line_to(*p)
    stroke(c, color, lw, alpha)


# ---------- faces ----------

def eye(c, x, y, r, p, iris, out, lid, look=1.0, far=1.0):
    """A big glossy cartoon eye. `lid` is the skin color, for half-closed eyes. `far` shrinks the eye that's turned away."""
    rx, ry = r * far, r * 1.12
    px, py = p.px * r * 0.28 * look, p.py * r * 0.22 * look
    st = p.eyes
    if st in ("closed", "happy"):
        c.new_path()
        if st == "closed":   # a soft downward curve
            smooth(c, [(x - rx, y - 1), (x, y + r * 0.45), (x + rx, y - 1)], closed=False)
        else:                # ^ ^
            smooth(c, [(x - rx, y + r * 0.35), (x, y - r * 0.45), (x + rx, y + r * 0.35)], closed=False)
        stroke(c, out, LW * 0.95)
        return
    big = 1.12 if st == "wide" else 1.0
    rx, ry = rx * big, ry * big
    if st == "focus":
        ry *= 0.85
    c.new_path()
    ell(c, x, y, rx, ry)
    paint(c, (0.13, 0.08, 0.07), out, LW * 0.8, shade=0)
    # colored iris low in the eye
    c.save()
    ell(c, x, y, rx - 0.5, ry - 0.5)
    c.clip()
    c.new_path()
    ell(c, x + px, y + py + ry * 0.35, rx * 0.95, ry * 0.75)
    paint(c, iris, shade=0)
    c.new_path()
    ell(c, x + px, y + py + ry * 0.1, rx * 0.5, ry * 0.55)
    paint(c, (0.08, 0.05, 0.05), shade=0)
    c.restore()
    # shine
    c.new_path()
    ell(c, x - rx * 0.32 + px * 0.5, y - ry * 0.38 + py * 0.5, rx * 0.36, ry * 0.3)
    paint(c, (1, 1, 1), shade=0)
    c.new_path()
    ell(c, x + rx * 0.35 + px * 0.5, y + ry * 0.35 + py * 0.5, rx * 0.16, ry * 0.14)
    paint(c, (1, 1, 1), shade=0, alpha=0.9)
    if p.sparkle:
        c.new_path()
        ell(c, x + rx * 0.3, y - ry * 0.5, rx * 0.12, ry * 0.11)
        paint(c, (1, 1, 1), shade=0)
    if st == "half":
        c.save()
        ell(c, x, y, rx + 1.6, ry + 1.6)
        c.clip()
        c.new_path()
        c.rectangle(x - rx - 3, y - ry - 3, 2 * rx + 6, ry + 3)
        paint(c, lid, shade=0)
        c.restore()
        line(c, [(x - rx - 0.5, y), (x + rx + 0.5, y)], out, LW * 0.9)
    if st == "sad":
        # the outer corner of the lid sags
        c.save()
        ell(c, x, y, rx + 1.6, ry + 1.6)
        c.clip()
        c.new_path()
        side = 1 if x > 0 else -1
        poly(c, [(x - rx - 3, y - ry - 3), (x + rx + 3, y - ry - 3), (x + side * (rx + 3), y - ry * 0.05), (x - side * (rx + 3), y - ry * 0.6)])
        paint(c, lid, shade=0)
        c.restore()
        c.new_path()
        c.move_to(x - side * (rx + 1), y - ry * 0.6)
        c.line_to(x + side * (rx + 1), y - ry * 0.05)
        stroke(c, out, LW * 0.9)
    if p.tear and st == "sad":
        c.new_path()
        tx = x + (rx * 0.7 if x > 0 else -rx * 0.7)
        smooth(c, [(tx, y + ry * 0.4), (tx + 3, y + ry + 4), (tx, y + ry + 7), (tx - 3, y + ry + 4)])
        paint(c, (0.62, 0.85, 1.0), (0.35, 0.6, 0.85), 1.2, shade=0)


def blush(c, x, y, rx, ry, amount):
    if amount <= 0:
        return
    c.new_path()
    ell(c, x, y, rx, ry)
    paint(c, (1.0, 0.55, 0.6), shade=0, alpha=0.45 * amount)


def mouth(c, x, y, w, p, out, inside=(0.55, 0.18, 0.2), tongue=(0.95, 0.5, 0.55)):
    m = p.mouth
    c.new_path()
    if m == "smile":
        smooth(c, [(x - w, y - 1), (x - w * 0.5, y + w * 0.35), (x, y), (x + w * 0.5, y + w * 0.35), (x + w, y - 1)], closed=False)
        stroke(c, out, THIN)
    elif m == "grin":
        smooth(c, [(x - w, y - 1), (x, y + w * 0.6), (x + w, y - 1)], closed=False)
        stroke(c, out, THIN)
    elif m == "flat":
        line(c, [(x - w * 0.6, y + 1), (x + w * 0.6, y + 1)], out)
    elif m == "frown":
        smooth(c, [(x - w * 0.8, y + w * 0.35), (x, y - w * 0.05), (x + w * 0.8, y + w * 0.35)], closed=False)
        stroke(c, out, THIN)
    elif m in ("open", "o"):
        if m == "open":
            smooth(c, [(x - w, y - 1), (x + w, y - 1), (x + w * 0.5, y + w * 0.9), (x - w * 0.5, y + w * 0.9)])
        else:
            ell(c, x, y + w * 0.35, w * 0.45, w * 0.5)
        paint(c, inside, out, THIN, shade=0)
        if m == "open":
            c.new_path()
            ell(c, x, y + w * 0.62, w * 0.45, w * 0.25)
            paint(c, tongue, shade=0)


# ---------- moving parts ----------

def arm_end(sx, sy, length, raise_, side, wave=0.0, forward=0.0):
    """A front leg or arm hanging from (sx, sy). 0 hangs down, 1 points straight up. side is -1 or 1."""
    a = math.radians(raise_ * 165 + wave * 28)
    a -= math.radians(forward * 40)  # toward the middle, for batting
    return sx + side * length * math.sin(a), sy + length * math.cos(a)


def place(c, p, size=1.0):
    """Moves to the pet's ground point in a cell and applies the whole-body pose. `size` is the pet's own scale."""
    c.translate(CW / 2 + p.dx, GROUND + p.dy)
    c.rotate(math.radians(p.rot))
    c.scale(p.sx * size, p.sy * size)


def head(c, p, ax, ay):
    c.translate(ax + p.hx, ay + p.hy)
    c.rotate(math.radians(p.tilt))
    c.scale(p.hs, p.hs)


SCRUFF = (96, 90)   # where the hand holds a carried pet in its cell. Same as Sprites.scruff in the app


def held(c, draw, p, grip, angle, size, dx=0, shrink=1.0):
    """Draws a whole view hanging from `grip`, a point on the pet, which ends up at SCRUFF. `size` and `dx` are the view's own
    scale and shift. `shrink` is for a pet too big to hang in its cell."""
    c.save()
    c.translate(*SCRUFF)
    c.rotate(math.radians(angle + p.sway))
    c.scale(shrink, shrink)
    c.translate(-(CW / 2 + dx + grip[0] * size), -(GROUND + grip[1] * size))
    draw(c, p)
    c.restore()


def upright(p, angle, at, rest, grip, size):
    """A pose whose head stays level, `at` pixels from the scruff, while the body turns under it. `rest` is the head's usual place."""
    a = angle + p.sway
    x, y = rot((at[0] / size, at[1] / size), -a)
    return p.but(hx=grip[0] + x - rest[0], hy=grip[1] + y - rest[1], tilt=p.tilt - a)


def fold(c, p, fill, out):
    """The skin of the neck, pulled up a little into the pinch. Drawn first, so the body covers its foot."""
    if not p.fold:
        return
    x, y = SCRUFF
    c.new_path()
    smooth(c, [(x - 9, y + 16), (x - 18, y + 1), (x - 18, y - 11), (x - 9, y - 13), (x, y - 7), (x + 8, y + 2), (x + 14, y + 20)])
    paint(c, fill, out, shade=0.05)
    line(c, [(x - 8, y), (x - 10, y + 9)], out, 1.4, alpha=0.5)

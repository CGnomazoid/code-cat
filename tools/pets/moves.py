"""The poses for each row of a pet sheet, the same for every pet. Rows and frame counts follow Astra's sheet."""
import math

from draw import Pose, TAU

BASE = Pose()


def idle():
    # A slow blink, eyes fully closed in the third frame (the app uses it for closed eyes), and a little breath.
    lids = ["open", "half", "closed", "half", "open", "open", "open"]
    breath = [0, 0.4, 0.8, 1, 0.8, 0.4, 0]
    return [BASE.but(eyes=e, sy=1 + b * 0.012, sx=1 - b * 0.006, tail=math.sin(i / 7 * TAU) * 0.5, extra=i / 7)
            for i, (e, b) in enumerate(zip(lids, breath))]


def run():
    return [BASE.but(view="side", phase=i / 8 * TAU, px=0.7, eyes="open", mouth="smile", extra=i / 8) for i in range(8)]


def wave():
    return [
        BASE.but(armR=0.5, waveR=-0.2, eyes="open", mouth="smile"),
        BASE.but(armR=0.74, waveR=0.35, eyes="happy", mouth="open", tilt=-4),
        BASE.but(armR=0.74, waveR=-0.35, eyes="happy", mouth="open", tilt=-5),
        BASE.but(armR=0.62, waveR=0.1, eyes="open", mouth="smile", tilt=-2),
    ]


def jump():
    return [
        BASE.but(sy=0.86, sx=1.08, eyes="closed", mouth="flat", droop=0.2, hy=3),
        BASE.but(sy=1.08, sx=0.95, dy=-8, armL=0.3, armR=0.3, eyes="wide", mouth="o", droop=-0.15),
        BASE.but(sy=1.03, dy=-26, armL=0.78, armR=0.78, tuck=1, eyes="happy", mouth="open", droop=-0.25),
        BASE.but(sy=1.04, dy=-16, armL=0.35, armR=0.35, tuck=0.5, eyes="open", mouth="o", droop=-0.1),
        BASE.but(sy=0.9, sx=1.06, eyes="happy", mouth="smile", droop=0.15, hy=2),
    ]


def sad():
    droop = [0, 0.25, 0.6, 0.9, 1, 1, 0.6, 0.2]
    eyes = ["open", "sad", "sad", "sad", "sad", "sad", "sad", "open"]
    return [BASE.but(droop=d, hy=d * 6, tilt=d * 3, eyes=e, py=0.5 * d, px=-0.2 * d, mouth="frown" if d > 0.2 else "flat",
                     sy=1 - d * 0.02, tear=(i in (4, 5)), blush=0.3, tail=-d * 0.6)
            for i, (d, e) in enumerate(zip(droop, eyes))]


def waiting():
    tilts = [-7, -4, 0, 4, 7, 2]
    hop = [0, -1, -2, -1, 0, 0]
    return [BASE.but(tilt=t, dy=h, clap=0.9, eyes="wide", sparkle=True, mouth="smile", py=-0.35, blush=0.8,
                     tail=math.sin(i / 6 * TAU), extra=i / 6) for i, (t, h) in enumerate(zip(tilts, hop))]


def paw():
    reach = [0, 0.45, 1, 0.55, 1, 0.25]
    return [BASE.but(paw=r, armR=0.25 + 0.35 * r, px=0.6, py=0.5, eyes="focus", mouth="o" if r > 0.9 else "flat",
                     tilt=4 * r, hx=2 * r, tail=r - 0.5) for r in reach]


def curious():
    lean = [0, 0.4, 0.8, 1, 0.8, 0.4]
    return [BASE.but(hy=4 * l, hx=2 * l, tilt=-11 * l, hs=1 + 0.05 * l, ty=0.35 * l, py=0.45 * l, eyes="wide",
                     mouth="o" if i in (2, 4) else "smile", sniff=1 if i in (2, 4) else 0, droop=-0.1 * l)
            for i, l in enumerate(lean)]


def gaze():
    """Sixteen directions, clockwise from straight up. Only the head moves."""
    out = []
    for d in range(16):
        a = d / 16 * TAU
        vx, vy = math.sin(a), -math.cos(a)
        # Big enough to read at the app's size, like Astra turning her whole head: the face slides, the head leans and the eyes follow.
        out.append(BASE.but(tx=vx * 1.5, ty=vy * 1.4, px=vx * 1.4, py=vy * 1.4, hx=vx * 7, hy=vy * 6, tilt=vx * 9))
    return out


def carried():
    """Held by the scruff: lifted, six that loop, then let go. The hand isn't drawn; the app adds it."""
    calm = BASE.but(view="carried", eyes="open", mouth="smile", tuck=1)
    loop = [calm.but(hang=1, sway=3 * math.sin(i / 6 * TAU), tail=math.sin(i / 6 * TAU - 1.1), tilt=1.5 * math.sin(i / 6 * TAU)) for i in range(6)]
    return [calm] + loop + [calm.but(fold=0, tilt=3)]


def rows():
    g = gaze()
    return [idle(), run(), None, wave(), jump(), sad(), waiting(), paw(), curious(), g[:8], g[8:], carried()]

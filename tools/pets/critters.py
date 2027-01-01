"""The five pets. Each draws itself sitting and facing you (`front`) and moving to the right (`side`)."""
import math

from draw import (LW, THIN, TAU, arm_end, blush, capsule, darker, ell, eye, fold, head, held, hexc, lighter, line, mix,
                  mouth, paint, place, poly, rot, rrect, smooth, stroke, upright)


def turned(p, k=1.0):
    """How far the face slides when the head turns, and how much the far eye shrinks."""
    return p.tx * 8 * k, p.ty * 6 * k


# ======================================================================
# Maple, a red fox
# ======================================================================

class Fox:
    id, name, gender = "maple", "Maple", "female"
    about = "A red fox who keeps a list of everything she's going to sniff later."
    OR = hexc("#EE8A3C")
    CREAM = hexc("#FFF3E3")
    SOCK = hexc("#5E3B2D")
    OUT = hexc("#3E2219")
    IRIS = hexc("#C27A2C")
    S = 1.12

    def tail(self, c, p, base, spread=1.0):
        a = p.tail * 9
        pts = [(16, -4), (40, -10), (60, -30), (68, -54), (60, -72), (46, -64), (42, -44), (32, -28), (16, -18)]
        pts = [rot(q, a, base) for q in pts]
        c.new_path()
        smooth(c, pts)
        paint(c, self.OR, self.OUT)
        tip = [(54, -52), (66, -50), (70, -62), (60, -76), (44, -66), (46, -56)]
        tip = [rot(q, a, base) for q in tip]
        c.save()
        c.new_path()
        smooth(c, pts)
        c.clip()
        c.new_path()
        smooth(c, tip)
        paint(c, self.CREAM, shade=0.05)
        c.restore()
        c.new_path()
        smooth(c, pts)
        stroke(c, self.OUT, LW)

    def ear(self, c, side, p):
        base = (side * 22, -34)
        lean = side * (p.droop * 48)
        pts = [rot(q, lean, base) for q in [(side * 8, -32), (side * 30, -76), (side * 40, -28)]]
        c.new_path()
        smooth(c, [pts[0], ((pts[0][0] + pts[1][0]) / 2 - side * 2, (pts[0][1] + pts[1][1]) / 2), pts[1],
                   ((pts[1][0] + pts[2][0]) / 2 + side * 3, (pts[1][1] + pts[2][1]) / 2), pts[2]], t=0.12)
        paint(c, self.OR, self.OUT)
        inner = [rot(q, lean, base) for q in [(side * 15, -36), (side * 29, -66), (side * 34, -34)]]
        c.new_path()
        smooth(c, inner, t=0.1)
        paint(c, self.CREAM, shade=0)
        tip = [rot(q, lean, base) for q in [(side * 24, -60), (side * 30, -76), (side * 35, -60)]]
        c.new_path()
        poly(c, tip)
        paint(c, self.SOCK, shade=0)
        c.new_path()
        smooth(c, [pts[0], ((pts[0][0] + pts[1][0]) / 2 - side * 2, (pts[0][1] + pts[1][1]) / 2), pts[1],
                   ((pts[1][0] + pts[2][0]) / 2 + side * 3, (pts[1][1] + pts[2][1]) / 2), pts[2]], t=0.12)
        stroke(c, self.OUT, LW)

    def leg(self, c, sx, sy, ex, ey, r=8.5, near=True):
        col = self.OR if near else darker(self.OR, 0.1)
        c.new_path()
        capsule(c, sx, sy, ex, ey, r + 1, r)
        paint(c, col, self.OUT)
        # dark sock on the lower half
        c.save()
        c.new_path()
        capsule(c, sx, sy, ex, ey, r + 1, r)
        c.clip()
        mx, my = sx + (ex - sx) * 0.8, sy + (ey - sy) * 0.8
        c.new_path()
        capsule(c, mx, my, ex, ey, r + 3, r + 3)
        paint(c, self.SOCK, shade=0.05)
        c.restore()
        c.new_path()
        capsule(c, sx, sy, ex, ey, r + 1, r)
        stroke(c, self.OUT, LW)

    def front(self, c, p):
        place(c, p, self.S)
        self.tail(c, p, (18, -12))
        # haunches
        for s in (-1, 1):
            c.new_path()
            ell(c, s * 25, -15, 19, 15)
            paint(c, self.OR, self.OUT)
        c.new_path()
        body = [(-24, -2), (-30, -26), (-20, -56), (0, -64), (20, -56), (30, -26), (24, -2)]
        smooth(c, body)
        paint(c, self.OR, self.OUT)
        c.save()
        c.new_path()
        smooth(c, body)
        c.clip()
        c.new_path()
        smooth(c, [(-14, -64), (14, -64), (16, -34), (0, -10), (-16, -34)])
        paint(c, self.CREAM, shade=0.04)
        c.restore()
        # back paws peeking out
        for s in (-1, 1):
            c.new_path()
            ell(c, s * 34, -5 - p.tuck * 8, 9, 6)
            paint(c, self.SOCK, self.OUT)
        self.arms(c, p, behind=True)
        c.save()
        head(c, p, 0, -66)
        self.face(c, p)
        c.restore()
        self.arms(c, p, behind=False)

    def arms(self, c, p, behind):
        for side, raise_ in ((-1, p.armL), (1, p.armR)):
            up = raise_ > 0.45 or (side == 1 and p.paw > 0)
            if up == behind:
                continue
            sx, sy = side * (10 + 8 * min(1, raise_ * 1.6)), -44
            if p.clap and raise_ < 0.2:
                sx, sy = side * 15, -46
                ex, ey = side * 11, -33
                self.leg(c, sx, sy, ex, ey, 6.5)
                c.new_path()
                ell(c, ex, ey - 1, 6, 5)
                paint(c, self.SOCK, self.OUT)
                continue
            wave = p.waveR if side == 1 else 0
            fwd = p.paw if side == 1 else 0
            ex, ey = arm_end(sx, sy, 36 - 12 * p.tuck, raise_, side, wave, fwd)
            self.leg(c, sx, sy, ex, ey, 7.5)
            c.new_path()
            ell(c, ex, ey + 1, 8.5 + (2 if side == 1 and p.paw > 0.9 else 0), 6.5)
            paint(c, self.SOCK, self.OUT)

    def face(self, c, p):
        for s in (-1, 1):
            self.ear(c, s, p)
        fx, fy = turned(p)
        shape = [(-42, -2), (-38, -24), (-22, -38), (0, -42), (22, -38), (38, -24), (42, -2),
                 (34, 8), (40, 14), (22, 18), (0, 22), (-22, 18), (-40, 14), (-34, 8)]
        c.new_path()
        smooth(c, shape)
        paint(c, self.OR, self.OUT)
        c.save()
        c.new_path()
        smooth(c, shape)
        c.clip()
        c.new_path()
        smooth(c, [(-40 + fx, 4), (-24 + fx, -8 + fy), (-6 + fx, 0 + fy), (0 + fx, -4 + fy), (6 + fx, 0 + fy),
                   (24 + fx, -8 + fy), (40 + fx, 4), (26 + fx, 22), (0 + fx, 26), (-26 + fx, 22)])
        paint(c, self.CREAM, shade=0.03)
        c.restore()
        c.new_path()
        smooth(c, shape)
        stroke(c, self.OUT, LW)
        for s in (-1, 1):
            far = 1 - max(0, -s * p.tx) * 0.2
            eye(c, s * 15 * (1 - abs(p.tx) * 0.12) + fx, -12 + fy, 8.2, p, self.IRIS, self.OUT, self.OR, far=far)
            blush(c, s * 26 + fx, 3 + fy, 6, 3.5, p.blush)
        nx, ny = fx * 1.15, 2 + fy * 1.1 - p.sniff
        c.new_path()
        smooth(c, [(nx - 5, ny - 2), (nx + 5, ny - 2), (nx, ny + 3.5)])
        paint(c, self.SOCK, self.OUT, THIN, shade=0)
        mouth(c, nx, ny + 6, 5.5, p, self.OUT)

    def side(self, c, p):
        ph = p.phase
        bob = -abs(math.sin(ph)) * 5
        place(c, p.but(dy=p.dy + bob, dx=p.dx - 3), self.S * 0.9)
        tilt = math.sin(ph) * 4
        c.rotate(math.radians(tilt))
        # far legs
        for (hx, hy), off in (((-20, -30), math.pi + 0.7), ((20, -30), 0.7)):
            a, L = math.sin(ph + off) * 0.85 * (1 - p.tuck) + 0.3 * p.tuck, 24 - 5 * p.tuck
            self.leg(c, hx, hy, hx + L * math.sin(a), hy + L * math.cos(a), 7, near=False)
        # tail streams out behind
        a = math.sin(ph) * 8 + p.tail * 8
        pts = [rot(q, a, (-30, -36)) for q in [(-26, -40), (-46, -52), (-70, -50), (-80, -38), (-68, -30), (-46, -30), (-30, -30)]]
        c.new_path()
        smooth(c, pts)
        paint(c, self.OR, self.OUT)
        c.save()
        c.new_path()
        smooth(c, pts)
        c.clip()
        c.new_path()
        ell(c, *rot((-78, -40), a, (-30, -36)), 12, 13)
        paint(c, self.CREAM, shade=0)
        c.restore()
        c.new_path()
        smooth(c, pts)
        stroke(c, self.OUT, LW)
        # body
        c.new_path()
        smooth(c, [(-34, -36), (-20, -50), (10, -52), (32, -46), (36, -32), (20, -22), (-20, -22), (-34, -28)])
        paint(c, self.OR, self.OUT)
        c.save()
        c.new_path()
        smooth(c, [(-34, -36), (-20, -50), (10, -52), (32, -46), (36, -32), (20, -22), (-20, -22), (-34, -28)])
        c.clip()
        c.new_path()
        ell(c, 18, -22, 22, 9)
        paint(c, self.CREAM, shade=0)
        c.restore()
        # near legs
        for (hx, hy), off in (((-18, -28), math.pi), ((22, -28), 0)):
            a, L = math.sin(ph + off) * 0.85 * (1 - p.tuck), 24 - 5 * p.tuck
            self.leg(c, hx, hy, hx + L * math.sin(a), hy + L * math.cos(a), 7.5)
        # head
        c.save()
        c.translate(38 + p.hx, -58 + p.hy + math.sin(ph * 2) * 1.2)
        c.rotate(math.radians(p.tilt))
        for dx, near in ((-8, False), (4, True)):
            base = (dx, -14)
            col = self.OR if near else darker(self.OR, 0.12)
            c.new_path()
            smooth(c, [(dx - 8, -12), (dx - 2, -44), (dx + 10, -12)], t=0.1)
            paint(c, col, self.OUT)
            c.new_path()
            poly(c, [(dx - 4, -32), (dx - 2, -44), (dx + 2, -32)])
            paint(c, self.SOCK, shade=0)
        hd = [(-22, -4), (-18, -20), (0, -26), (16, -20), (22, -10), (40, -2), (40, 6), (24, 10), (4, 16), (-16, 12)]
        c.new_path()
        smooth(c, hd)
        paint(c, self.OR, self.OUT)
        c.save()
        c.new_path()
        smooth(c, hd)
        c.clip()
        c.new_path()
        smooth(c, [(-10, 4), (10, -2), (40, 2), (38, 10), (10, 18), (-12, 16)])
        paint(c, self.CREAM, shade=0)
        c.restore()
        c.new_path()
        smooth(c, hd)
        stroke(c, self.OUT, LW)
        c.new_path()
        ell(c, 40, 1, 3.5, 3)
        paint(c, self.SOCK, shade=0)
        eye(c, 12, -8, 7, p.but(px=0.8), self.IRIS, self.OUT, self.OR, far=0.8)
        blush(c, 14, 4, 5, 3, p.blush)
        c.new_path()
        smooth(c, [(28, 8), (32, 10), (36, 8)], closed=False)
        stroke(c, self.OUT, THIN)
        c.restore()

    def carried(self, c, p):
        size, grip, a = self.S * 0.9, (24, -47), -36 - 30 * p.hang
        fold(c, p, self.OR, self.OUT)
        held(c, self.side, upright(p, a, (24, -4), (38, -58), grip, size), grip, a, size, dx=-3)



# ======================================================================
# Sprocket, a small robot
# ======================================================================

class Robot:
    id, name, gender = "sprocket", "Sprocket", "male"
    about = "A tiny robot who runs on compliments and the occasional firmware update."
    SHELL = hexc("#EEF2F6")
    TRIM = hexc("#C7D2DC")
    TEAL = hexc("#3CBFAF")
    SCREEN = hexc("#1E2B3B")
    GLOW = hexc("#7DF4E6")
    METAL = hexc("#7C8A98")
    BULB = hexc("#FF8A5B")
    OUT = hexc("#263240")
    S = 1.02

    def glow(self, c, path, alpha=1.0):
        c.save()
        c.set_line_width(5)
        c.append_path(path)
        c.set_source_rgba(*self.GLOW, 0.25 * alpha)
        c.set_line_join(1)
        c.stroke_preserve()
        c.set_source_rgba(*self.GLOW, alpha)
        c.fill()
        c.restore()

    def screen_eye(self, c, x, y, p, side):
        w, h = 11, 17
        st = p.eyes
        x += p.px * 3.5
        y += p.py * 3
        c.new_path()
        if st == "closed":
            c.save(); line(c, [(x - w / 2 - 1, y + 2), (x + w / 2 + 1, y + 2)], self.GLOW, 3.2); c.restore()
            return
        if st == "happy":
            line(c, [(x - w / 2 - 1, y + 3), (x, y - 4), (x + w / 2 + 1, y + 3)], self.GLOW, 3.4)
            return
        if st == "half":
            rrect(c, x - w / 2, y - 1, w, h / 2 + 1, 3)
        elif st == "sad":
            # slanted top, low at the outside
            c.move_to(x - w / 2, y - h / 2 + (6 if side < 0 else 0))
            c.line_to(x + w / 2, y - h / 2 + (6 if side > 0 else 0))
            c.line_to(x + w / 2, y + h / 2 - 3)
            c.curve_to(x + w / 2, y + h / 2 + 1, x - w / 2, y + h / 2 + 1, x - w / 2, y + h / 2 - 3)
            c.close_path()
        elif st == "focus":
            rrect(c, x - w / 2, y - h / 2 + 4, w, h - 6, 4)
        else:
            k = 1.15 if st == "wide" else 1.0
            rrect(c, x - w * k / 2, y - h * k / 2, w * k, h * k, 5)
        path = c.copy_path()
        c.new_path()
        self.glow(c, path)
        if st in ("open", "wide", "focus", "half"):
            c.new_path()
            ell(c, x - 2, y - (2 if st == "half" else 4), 2.2, 2.2)
            paint(c, (1, 1, 1), shade=0, alpha=0.9)
        if p.sparkle:
            c.new_path(); ell(c, x + 2.5, y + 3, 1.3, 1.3); paint(c, (1, 1, 1), shade=0)
        if p.tear and st == "sad":
            c.new_path()
            smooth(c, [(x + side * 3, y + 8), (x + side * 6, y + 14), (x + side * 3, y + 17), (x, y + 14)])
            paint(c, self.GLOW, shade=0, alpha=0.8)

    def screen_mouth(self, c, x, y, p):
        m = p.mouth
        c.new_path()
        if m in ("smile", "grin"):
            smooth(c, [(x - 6, y - 1), (x, y + 3.5), (x + 6, y - 1)], closed=False)
            c.save(); stroke(c, self.GLOW, 2.6); c.restore()
        elif m == "frown":
            smooth(c, [(x - 5, y + 3), (x, y), (x + 5, y + 3)], closed=False)
            stroke(c, self.GLOW, 2.6)
        elif m == "flat":
            line(c, [(x - 4, y + 1), (x + 4, y + 1)], self.GLOW, 2.6)
        else:
            rrect(c, x - (6 if m == "open" else 3.5), y - 1, 12 if m == "open" else 7, 7 if m == "open" else 6, 3)
            path = c.copy_path(); c.new_path(); self.glow(c, path)

    def antenna(self, c, p, x0, y0):
        d = max(-0.3, p.droop)
        tip = (x0 + d * 16 + p.tilt * 0.1, y0 - 20 + max(0, d) * 9)
        mid = (x0 + d * 4, y0 - 11)
        c.new_path()
        smooth(c, [(x0, y0), mid, tip], closed=False)
        stroke(c, self.OUT, 5.5)
        c.new_path()
        smooth(c, [(x0, y0), mid, tip], closed=False)
        stroke(c, self.METAL, 2.6)
        c.new_path()
        ell(c, tip[0], tip[1], 7, 7)
        c.set_source_rgba(*self.BULB, 0.28)
        c.fill()
        c.new_path()
        ell(c, tip[0], tip[1], 4.6, 4.6)
        paint(c, self.BULB, self.OUT, 2.2, shade=0.1)
        c.new_path()
        ell(c, tip[0] - 1.4, tip[1] - 1.6, 1.4, 1.2)
        paint(c, (1, 1, 1), shade=0, alpha=0.85)

    def arm(self, c, sx, sy, ex, ey, r=5):
        c.new_path()
        capsule(c, sx, sy, ex, ey, r)
        paint(c, self.METAL, self.OUT, 2.6)
        c.new_path()
        ell(c, ex, ey, 7.5, 7.5)
        paint(c, self.SHELL, self.OUT)
        c.new_path()
        ell(c, ex, ey, 3, 3)
        paint(c, self.TRIM, shade=0)

    def front(self, c, p):
        place(c, p, self.S)
        # legs and feet
        for s in (-1, 1):
            lift = p.tuck * 7
            c.new_path()
            rrect(c, s * 13 - 6, -20 - lift, 12, 16, 4)
            paint(c, self.METAL, self.OUT, 2.6)
            c.new_path()
            rrect(c, s * 13 - 11, -8 - lift, 22, 9, 4.5)
            paint(c, self.TRIM, self.OUT)
        self.arms(c, p, behind=True)
        # body
        c.new_path()
        rrect(c, -27, -56, 54, 42, 13)
        paint(c, self.SHELL, self.OUT)
        c.new_path()
        rrect(c, -15, -48, 30, 22, 6)
        paint(c, self.TRIM, self.OUT, THIN, shade=0.05)
        # a light on the chest that pulses
        pulse = 0.6 + 0.4 * math.sin(p.extra * TAU)
        c.new_path()
        ell(c, 0, -37, 6.5, 6.5)
        c.set_source_rgba(*self.TEAL, 0.3 * pulse)
        c.fill()
        c.new_path()
        ell(c, 0, -37, 4.2, 4.2)
        paint(c, mix(self.TEAL, self.GLOW, 0.5 * pulse), self.OUT, 1.6, shade=0)
        for bx in (-9, 9):
            c.new_path(); ell(c, bx, -30, 1.6, 1.6); paint(c, self.METAL, shade=0)
        c.new_path()
        rrect(c, -7, -62, 14, 8, 3)
        paint(c, self.METAL, self.OUT, 2.4)
        c.save()
        head(c, p, 0, -60)
        self.face(c, p)
        c.restore()
        self.arms(c, p, behind=False)

    def arms(self, c, p, behind):
        for side, raise_ in ((-1, p.armL), (1, p.armR)):
            up = raise_ > 0.45 or (side == 1 and p.paw > 0)
            if up and behind:
                continue
            sx, sy = side * 26, -48
            if p.clap and raise_ < 0.2:
                if not behind:
                    self.arm(c, sx, sy, side * 8, -38, 4.2)
                continue
            if not up and behind:
                continue
            if not up and not behind:
                ex, ey = arm_end(sx, sy, 26, 0.07, side)
                self.arm(c, sx, sy, ex, ey, 4.2)
                continue
            wave = p.waveR if side == 1 else 0
            fwd = p.paw if side == 1 else 0
            ex, ey = arm_end(sx, sy, 26 - 6 * p.tuck, raise_, side, wave, fwd)
            self.arm(c, sx, sy, ex, ey, 4.2)

    def face(self, c, p):
        fx, fy = turned(p, 0.8)
        self.antenna(c, p, -fx * 0.3, -64)
        for s in (-1, 1):
            c.new_path()
            ell(c, s * (45 - fx * 0.3 * s), -33, 7, 11)
            paint(c, self.TEAL, self.OUT)
        c.new_path()
        rrect(c, -44, -66, 88, 64, 22)
        paint(c, self.SHELL, self.OUT)
        c.new_path()
        rrect(c, -35 + fx, -57 + fy * 0.6, 70, 46, 15)
        paint(c, self.SCREEN, self.OUT, 2.6, shade=0)
        # screen shine
        c.new_path()
        smooth(c, [(-28 + fx, -50 + fy * 0.6), (-14 + fx, -53 + fy * 0.6), (-24 + fx, -46 + fy * 0.6)])
        paint(c, (1, 1, 1), shade=0, alpha=0.12)
        sp = 14 * (1 - abs(p.tx) * 0.12)
        for s in (-1, 1):
            self.screen_eye(c, s * sp + fx * 1.3, -36 + fy, p, s)
            if p.blush > 0:
                c.new_path()
                rrect(c, s * 25 + fx * 1.3 - 3.5, -24 + fy, 7, 3.5, 1.7)
                paint(c, (1.0, 0.55, 0.65), shade=0, alpha=0.65 * p.blush)
        self.screen_mouth(c, fx * 1.3, -23 + fy - p.sniff, p)

    def side(self, c, p):
        ph = p.phase
        bob = -abs(math.sin(ph)) * 3
        place(c, p.but(dy=p.dy + bob), self.S)
        # far leg, far arm
        for off, near in ((math.pi, False), (0, True)):
            if near:
                c.new_path()
                rrect(c, -24, -56, 46, 42, 13)
                paint(c, self.SHELL, self.OUT)
                c.new_path()
                rrect(c, 2, -48, 16, 20, 5)
                paint(c, self.TRIM, self.OUT, THIN, shade=0.05)
                c.new_path()
                rrect(c, -7, -62, 14, 8, 3)
                paint(c, self.METAL, self.OUT, 2.4)
            fx = math.sin(ph + off) * 12
            lift = max(0, math.cos(ph + off)) * 8
            col = self.METAL if near else darker(self.METAL, 0.15)
            c.new_path()
            rrect(c, fx - 6, -20 - lift, 12, 16, 4)
            paint(c, col, self.OUT, 2.6)
            c.new_path()
            rrect(c, fx - 9, -8 - lift, 22, 9, 4.5)
            paint(c, self.TRIM if near else darker(self.TRIM, 0.15), self.OUT)
            a = -math.sin(ph + off) * 0.9
            sx, sy = -2, -48
            ex, ey = sx + 24 * math.sin(a), sy + 24 * math.cos(a)
            if near:
                pass
            self.arm(c, sx, sy, ex, ey, 4.2)
        c.save()
        c.translate(0, -60 + math.sin(ph * 2) * 1.2)
        c.rotate(math.radians(math.sin(ph) * 2))
        self.antenna(c, p.but(droop=(0.9 if p.tuck else -0.6) + 0.25 * math.sin(ph * 2)), -6, -64)
        c.new_path()
        ell(c, -26, -33, 8, 11)
        paint(c, self.TEAL, self.OUT)
        c.new_path()
        rrect(c, -36, -66, 72, 64, 22)
        paint(c, self.SHELL, self.OUT)
        c.new_path()
        ell(c, -24, -33, 8, 11)
        paint(c, self.TEAL, self.OUT)
        c.new_path()
        rrect(c, -8, -57, 44, 46, 14)
        paint(c, self.SCREEN, self.OUT, 2.6, shade=0)
        q = p.but(px=0.8, py=0)
        self.screen_eye(c, 8, -36, q, -1)
        self.screen_eye(c, 26, -36, q, 1)
        if p.blush > 0:
            c.new_path(); rrect(c, 26, -24, 7, 3.5, 1.7); paint(c, (1.0, 0.55, 0.65), shade=0, alpha=0.65 * p.blush)
        self.screen_mouth(c, 20, -23, p)
        c.restore()

    def carried(self, c, p):
        # No scruff on a robot, so there's a handle on his back.
        x, y = 96, 90
        for col, w in ((self.OUT, 8), (self.METAL, 3.4)):
            c.new_path()
            smooth(c, [(x + 8, y - 4), (x - 8, y - 11), (x - 17, y - 2), (x - 8, y + 12), (x + 8, y + 14)], closed=False)
            stroke(c, col, w)
        held(c, self.side, p, (-27, -50), 2 + 6 * p.hang, self.S, shrink=0.92)



# ======================================================================
# Pinch, a coral crab
# ======================================================================

class Crab:  # noqa
    id, name, gender = "pinch", "Pinch", "male"
    about = "A warm little crab with strong opinions about tidy code and soft sand."
    SHELL = hexc("#DE7356")
    DEEP = hexc("#C0573E")
    BELLY = hexc("#F7C0A6")
    OUT = hexc("#4A2118")
    IRIS = hexc("#3B2A26")
    S = 1.14

    def claw(self, c, cx, cy, ang, open_, size=1.0, near=True):
        """A claw at (cx, cy) pointing `ang` degrees (0 is up), its pincer `open_` from 0 shut to 1 wide."""
        col = self.SHELL if near else darker(self.SHELL, 0.1)
        c.save()
        c.translate(cx, cy)
        c.rotate(math.radians(ang))
        c.scale(size, size)
        gap = 6 + 22 * open_
        # the moving finger, on the inside
        c.save()
        c.translate(-3, -6)
        c.rotate(math.radians(-gap))
        c.new_path()
        smooth(c, [(0, 0), (-6, -6), (-5, -20), (0, -26), (4, -16), (5, -4)])
        paint(c, col, self.OUT)
        c.restore()
        # the hand and fixed finger
        c.new_path()
        smooth(c, [(-12, 8), (-14, -6), (-6, -14), (2, -30), (8, -26), (14, -12), (14, 4), (4, 12)])
        paint(c, col, self.OUT)
        c.new_path()
        ell(c, 6, -2, 3, 4.5, -10)
        paint(c, (1, 1, 1), shade=0, alpha=0.35)
        c.restore()

    def legs(self, c, p, phase=None):
        for s in (-1, 1):
            for k in range(3):
                bx, by = s * (26 + k * 7), -20 + k * 2
                kick = 0
                if phase is not None:
                    kick = math.sin(phase * 2 + k * 2.1 + (0 if s > 0 else math.pi))
                knee = (s * (40 + k * 8), -28 + k * 3 - max(0, kick) * 5)
                foot = (s * (44 + k * 9) + kick * 3, -2 - max(0, kick) * 6 - p.tuck * 10)
                for a, b, r in ((( bx, by), knee, 4.4), (knee, foot, 3.8)):
                    c.new_path()
                    capsule(c, a[0], a[1], b[0], b[1], r, r - 0.8)
                    paint(c, self.DEEP, self.OUT, 2.6, shade=0.05)

    def stalk_eye(self, c, x, y, bx, by, p, side):
        c.new_path()
        smooth(c, [(bx, by), ((bx + x) / 2 + side * 1.5, (by + y) / 2), (x, y + 6)], closed=False)
        stroke(c, self.OUT, 9.5)
        c.new_path()
        smooth(c, [(bx, by), ((bx + x) / 2 + side * 1.5, (by + y) / 2), (x, y + 6)], closed=False)
        stroke(c, self.SHELL, 5)
        c.new_path()
        ell(c, x, y, 11, 11.5)
        paint(c, (1, 1, 1), self.OUT, LW, shade=0.06)
        st = p.eyes
        if st in ("closed", "happy"):
            c.save(); ell(c, x, y, 11, 11.5); c.clip()
            c.new_path(); c.rectangle(x - 14, y - 14, 28, 28); paint(c, self.SHELL, shade=0.1)
            c.restore()
            c.new_path(); ell(c, x, y, 11, 11.5); stroke(c, self.OUT, LW)
            c.new_path()
            if st == "closed":
                smooth(c, [(x - 7, y), (x, y + 4), (x + 7, y)], closed=False)
            else:
                smooth(c, [(x - 7, y + 3), (x, y - 4), (x + 7, y + 3)], closed=False)
            stroke(c, self.OUT, 2.6)
            return
        q = p.but(eyes="wide" if st == "wide" else "focus" if st == "focus" else "open")
        r = 7.6 if st != "wide" else 8.4
        eye(c, x + p.px * 2.5, y + p.py * 2.5, r, q.but(px=p.px * 0.6, py=p.py * 0.6), self.IRIS, self.OUT, (1, 1, 1))
        if st == "half":
            c.save(); ell(c, x, y, 11, 11.5); c.clip()
            c.new_path(); c.rectangle(x - 14, y - 14, 28, 14); paint(c, self.SHELL, shade=0.1)
            c.restore()
            line(c, [(x - 11, y), (x + 11, y)], self.OUT, 2.6)
            c.new_path(); ell(c, x, y, 11, 11.5); stroke(c, self.OUT, LW)
        if st == "sad":
            c.save(); ell(c, x, y, 11, 11.5); c.clip()
            c.new_path(); poly(c, [(x - 14, y - 14), (x + 14, y - 14), (x + side * 14, y - 1), (x - side * 14, y - 8)]); paint(c, self.SHELL, shade=0.1)
            c.restore()
            line(c, [(x - side * 12, y - 8), (x + side * 12, y - 1)], self.OUT, 2.6)
            c.new_path(); ell(c, x, y, 11, 11.5); stroke(c, self.OUT, LW)

    def front(self, c, p, phase=None):
        place(c, p, self.S)
        self.legs(c, p, phase)
        # claws and arms behind or in front
        bob = 0 if phase is None else math.sin(phase * 2) * 2
        claws = []
        for side, raise_ in ((-1, p.armL), (1, p.armR)):
            sx, sy = side * 34, -34
            if side == 1 and p.paw:
                ex, ey = side * (52 - 10 * p.paw), -40 - 8 * p.paw
                ang, op = side * (30 + 30 * p.paw), 0.8 - 0.8 * (p.paw > 0.9)
            elif p.clap and raise_ < 0.2:
                ex, ey = side * 44, -58
                ang, op = side * 14, 0.15 + 0.5 * abs(math.sin(p.extra * TAU * 2 + side))
            elif raise_ > 0.05:
                ex, ey = arm_end(sx, sy, 26 - 8 * p.tuck, max(0.3, raise_), side, p.waveR if side == 1 else 0)
                ang = side * (raise_ * 70 - 10) + (p.waveR * 15 if side == 1 else 0)
                op = 0.5 + 0.5 * math.sin((p.waveR + 1) * 3)
            else:
                ex, ey = side * 52, -44 + bob
                ang, op = side * 18, 0.25
            claws.append((side, sx, sy, ex, ey, ang, op))
        body = [(-46, -22), (-44, -40), (-30, -54), (-14, -58), (0, -57), (14, -58), (30, -54), (44, -40), (46, -22), (34, -12), (0, -9), (-34, -12)]
        for side, sx, sy, ex, ey, ang, op in claws:
            c.new_path()
            mid = ((sx + ex) / 2 + side * 6, (sy + ey) / 2 + 6)
            capsule(c, sx, sy, mid[0], mid[1], 6, 5.5)
            paint(c, self.DEEP, self.OUT, 2.6)
            c.new_path()
            capsule(c, mid[0], mid[1], ex, ey + 6, 5.5, 5)
            paint(c, self.SHELL, self.OUT, 2.6)
        c.save()
        c.translate(p.hx * 0.6, p.hy * 0.8 + bob * 0.5)
        c.rotate(math.radians(p.tilt * 0.4))
        c.new_path()
        smooth(c, body)
        paint(c, self.SHELL, self.OUT)
        c.save()
        c.new_path(); smooth(c, body); c.clip()
        c.new_path(); ell(c, 0, -14, 34, 13); paint(c, self.BELLY, shade=0.03)
        # little spots on the shell
        for x, y, r in ((-24, -44, 3), (-30, -36, 2), (22, -46, 2.6), (30, -38, 2)):
            c.new_path(); ell(c, x, y, r, r); paint(c, self.DEEP, shade=0, alpha=0.55)
        c.restore()
        c.new_path(); smooth(c, body); stroke(c, self.OUT, LW)
        fx, fy = turned(p, 0.9)
        # eye stalks
        for s in (-1, 1):
            d = p.droop
            bx, by = s * 13 + fx * 0.3, -55
            ang = s * (12 + d * 50) + p.tilt * 0.5
            L = 24 - max(0, d) * 6 + max(0, -d) * 4
            x, y = bx + L * math.sin(math.radians(ang)) + fx * 0.8, by - L * math.cos(math.radians(ang)) + fy * 0.5
            far = 1 - max(0, -s * p.tx) * 0.15
            self.stalk_eye(c, x, y, bx, by, p, s)
        blush(c, -20 + fx, -27 + fy * 0.4, 6, 3.5, p.blush)
        blush(c, 20 + fx, -27 + fy * 0.4, 6, 3.5, p.blush)
        mouth(c, fx, -30 + fy * 0.4 - p.sniff, 6, p, self.OUT)
        c.restore()
        for side, sx, sy, ex, ey, ang, op in claws:
            self.claw(c, ex, ey, ang, op, 1.0)

    def side(self, c, p):
        # Crabs walk sideways, so running is the front view, scuttling, eyes on the way ahead.
        self.front(c, p.but(view="front", dy=-abs(math.sin(p.phase * 2)) * 3, rot=math.sin(p.phase * 2) * 3, px=0.9, tx=0.3), phase=p.phase)

    def carried(self, c, p):
        # Held by the edge of his shell, claws and legs hanging.
        held(c, self.front, p, (-35, -50), 25 + 10 * p.hang, self.S, shrink=0.81)



# ======================================================================
# Mochi, an axolotl
# ======================================================================

class Axolotl:
    id, name, gender = "mochi", "Mochi", "female"
    about = "A pink axolotl who smiles at everything, including problems."
    PINK = hexc("#F6A9C2")
    BELLY = hexc("#FFDCE8")
    GILL = hexc("#E35B8C")
    GILL_L = hexc("#F286AB")
    OUT = hexc("#5B2439")
    IRIS = hexc("#4A2A3A")
    S = 1.24

    def gill(self, c, bx, by, ang, length=22, near=True):
        tip = (bx + length * math.sin(math.radians(ang)), by - length * math.cos(math.radians(ang)))
        col = self.GILL if near else darker(self.GILL, 0.1)
        c.new_path()
        capsule(c, bx, by, tip[0], tip[1], 4.6, 5.6)
        paint(c, col, self.OUT, 2.6)
        # frills along it
        for t in (0.45, 0.72, 0.95):
            x, y = bx + (tip[0] - bx) * t, by + (tip[1] - by) * t
            c.new_path()
            ell(c, x, y, 2.6, 2.6)
            paint(c, self.GILL_L, shade=0)

    def tail(self, c, p, base, flip=1):
        a = p.tail * 10
        pts = [(14, -6), (36, -8), (56, -20), (64, -38), (56, -36), (44, -24), (24, -16), (12, -16)]
        pts = [rot((x * flip, y), a * flip, base) for x, y in pts]
        c.new_path()
        smooth(c, pts)
        paint(c, self.PINK, self.OUT)
        fin = [(30, -12), (50, -22), (62, -40), (66, -30), (54, -14), (36, -6)]
        c.save()
        c.new_path(); smooth(c, pts); c.clip()
        c.new_path(); smooth(c, [rot((x * flip, y), a * flip, base) for x, y in fin]); paint(c, self.BELLY, shade=0, alpha=0.7)
        c.restore()
        c.new_path(); smooth(c, pts); stroke(c, self.OUT, LW)

    def front(self, c, p):
        place(c, p, self.S)
        self.tail(c, p, (14, -10))
        body = [(-22, -2), (-27, -24), (-17, -48), (0, -52), (17, -48), (27, -24), (22, -2)]
        c.new_path(); smooth(c, body); paint(c, self.PINK, self.OUT)
        c.save()
        c.new_path(); smooth(c, body); c.clip()
        c.new_path(); smooth(c, [(-13, -46), (13, -46), (16, -18), (0, -4), (-16, -18)]); paint(c, self.BELLY, shade=0.04)
        c.restore()
        c.new_path(); smooth(c, body); stroke(c, self.OUT, LW)
        for s in (-1, 1):
            c.new_path()
            ell(c, s * 22, -5 - p.tuck * 8, 10, 6.5)
            paint(c, self.PINK, self.OUT)
            for k in (-1, 0, 1):
                c.new_path(); ell(c, s * 22 + k * 5, -1 - p.tuck * 8, 1.4, 1.4); paint(c, self.OUT, shade=0, alpha=0.4)
        self.arms(c, p, behind=True)
        c.save()
        head(c, p, 0, -52)
        self.face(c, p)
        c.restore()
        self.arms(c, p, behind=False)

    def arms(self, c, p, behind):
        for side, raise_ in ((-1, p.armL), (1, p.armR)):
            up = raise_ > 0.45 or (side == 1 and p.paw > 0)
            if up == behind:
                continue
            sx, sy = side * (14 + 8 * min(1, raise_ * 1.6)), -38
            if p.clap and raise_ < 0.2:
                ex, ey = side * 7, -30
            else:
                ex, ey = arm_end(sx, sy, 24 - 6 * p.tuck, raise_, side, p.waveR if side == 1 else 0, p.paw if side == 1 else 0)
            c.new_path()
            capsule(c, sx, sy, ex, ey, 6.2, 5.6)
            paint(c, self.PINK, self.OUT, 2.8)
            c.new_path()
            ell(c, ex, ey, 6.6, 6)
            paint(c, self.PINK, self.OUT, 2.6)

    def face(self, c, p):
        fx, fy = turned(p, 0.9)
        d = p.droop
        for s in (-1, 1):
            for k, (by, ang) in enumerate(((-34, -58), (-24, -84), (-13, -108))):
                a = s * (-ang - d * 35)
                self.gill(c, s * (36 - k * 1) - fx * 0.2, by + 6, a + p.tilt * 0.2, 21 - k * 2, near=True)
        shape = [(-44, -18), (-36, -38), (0, -46), (36, -38), (44, -18), (38, 0), (0, 8), (-38, 0)]
        c.new_path(); smooth(c, shape); paint(c, self.PINK, self.OUT)
        c.save()
        c.new_path(); smooth(c, shape); c.clip()
        c.new_path(); ell(c, fx, 6 + fy * 0.5, 30, 12); paint(c, self.BELLY, shade=0, alpha=0.8)
        c.restore()
        c.new_path(); smooth(c, shape); stroke(c, self.OUT, LW)
        for s in (-1, 1):
            far = 1 - max(0, -s * p.tx) * 0.2
            eye(c, s * 22 * (1 - abs(p.tx) * 0.12) + fx, -22 + fy, 7.2, p, self.IRIS, self.OUT, self.PINK, far=far)
            blush(c, s * 31 + fx, -9 + fy, 6, 3.5, p.blush + 0.2)
        m = p.mouth
        if m == "smile":
            c.new_path()
            smooth(c, [(-12 + fx, -10 + fy), (fx, -4 + fy), (12 + fx, -10 + fy)], closed=False)
            stroke(c, self.OUT, THIN + 0.3)
        else:
            mouth(c, fx, -9 + fy - p.sniff, 7, p, self.OUT)

    def side(self, c, p):
        ph = p.phase
        bob = -abs(math.sin(ph)) * 2.5
        place(c, p.but(dy=p.dy + bob, dx=p.dx - 4), self.S * 0.84)
        # far legs
        for hx, off in ((-14, math.pi + 0.5), (22, 0.5)):
            a = math.sin(ph + off) * 0.8 * (1 - p.tuck) + 0.3 * p.tuck
            c.new_path(); capsule(c, hx, -18, hx + 12 * math.sin(a), -18 + 12 * math.cos(a), 5.5, 5)
            paint(c, darker(self.PINK, 0.12), self.OUT, 2.6)
        # tail wiggles
        w = math.sin(ph) + p.tail
        pts = [(-24, -30), (-44, -34 + w * 3), (-64, -28 - w * 4), (-80, -36 - w * 6), (-74, -22 - w * 3), (-52, -16 + w * 3), (-26, -14)]
        c.new_path(); smooth(c, pts); paint(c, self.PINK, self.OUT)
        c.save(); c.new_path(); smooth(c, pts); c.clip()
        c.new_path(); smooth(c, [(-46, -36 + w * 3), (-66, -32 - w * 4), (-84, -40 - w * 6), (-80, -26), (-60, -26)]); paint(c, self.BELLY, shade=0, alpha=0.7)
        c.restore()
        c.new_path(); smooth(c, pts); stroke(c, self.OUT, LW)
        body = [(-30, -24), (-18, -38), (12, -40), (30, -32), (30, -16), (10, -10), (-20, -11)]
        c.new_path(); smooth(c, body); paint(c, self.PINK, self.OUT)
        c.save(); c.new_path(); smooth(c, body); c.clip()
        c.new_path(); ell(c, 2, -10, 26, 7); paint(c, self.BELLY, shade=0)
        c.restore()
        c.new_path(); smooth(c, body); stroke(c, self.OUT, LW)
        for hx, off in ((-12, math.pi), (24, 0)):
            a = math.sin(ph + off) * 0.8 * (1 - p.tuck)
            ex, ey = hx + 11 * math.sin(a), -16 + 10.5 * math.cos(a)
            c.new_path(); capsule(c, hx, -16, ex, ey, 6, 5.4); paint(c, self.PINK, self.OUT, 2.6)
        c.save()
        c.translate(40 + p.hx, -36 + p.hy + math.sin(ph * 2) * 1)
        c.rotate(math.radians(p.tilt))
        for k, ang in enumerate((-30, -60, -92)):
            self.gill(c, -14, -12 + k * 6, ang + math.sin(ph * 2 + k) * 6, 18 - k * 2)
        hd = [(-26, -4), (-20, -22), (4, -28), (24, -20), (30, -4), (22, 10), (-4, 14), (-22, 8)]
        c.new_path(); smooth(c, hd); paint(c, self.PINK, self.OUT)
        c.save(); c.new_path(); smooth(c, hd); c.clip()
        c.new_path(); ell(c, 6, 12, 24, 8); paint(c, self.BELLY, shade=0, alpha=0.8)
        c.restore()
        c.new_path(); smooth(c, hd); stroke(c, self.OUT, LW)
        eye(c, 12, -8, 6.6, p.but(px=0.8), self.IRIS, self.OUT, self.PINK, far=0.85)
        blush(c, 14, 3, 5, 3, p.blush + 0.2)
        c.new_path(); smooth(c, [(14, 6), (22, 8), (29, 4)], closed=False); stroke(c, self.OUT, THIN + 0.3)
        c.restore()

    def carried(self, c, p):
        size, grip, a = self.S * 0.84, (20, -36), -36 - 30 * p.hang
        fold(c, p, self.PINK, self.OUT)
        held(c, self.side, upright(p, a, (27, -2), (40, -36), grip, size), grip, a, size, dx=-4)


# ======================================================================
# Pip, a duckling
# ======================================================================

class Duck:
    id, name, gender = "pip", "Pip", "male"
    about = "A brave duckling who follows your cursor like it's his mother."
    YEL = hexc("#FFD54A")
    WING = hexc("#F7C238")
    BEAK = hexc("#FF9B30")
    OUT = hexc("#5C3A12")
    IRIS = hexc("#3A2614")
    S = 1.3

    def foot(self, c, x, y, near=True, flip=1):
        col = self.BEAK if near else darker(self.BEAK, 0.12)
        c.new_path()
        smooth(c, [(x - 10 * flip, y), (x - 8 * flip, y - 6), (x, y - 7), (x + 8 * flip, y - 6), (x + 11 * flip, y), (x + 4 * flip, y - 1), (x, y + 0.5), (x - 4 * flip, y - 1)])
        paint(c, col, self.OUT, 2.6, shade=0.05)

    def wing(self, c, sx, sy, raise_, side, wave=0.0, near=True):
        a = raise_ * 120 + wave * 25
        pts = [(0, 0), (side * 8, 4), (side * 12, 16), (side * 6, 28), (side * 1, 24), (-side * 2, 10)]
        pts = [rot(q, -side * a, (0, 0)) for q in pts]
        pts = [(sx + x, sy + y) for x, y in pts]
        c.new_path(); smooth(c, pts); paint(c, self.WING if near else darker(self.WING, 0.08), self.OUT)

    def tuft(self, c, p, x, y):
        d = p.droop
        for k, (dx, ang, L) in enumerate(((-4, -20, 11), (0, 5, 14), (5, 30, 10))):
            a = ang + d * 40 * (1 if dx >= 0 else -1) + (d * 50 if dx == 0 else 0)
            tip = (x + dx + L * math.sin(math.radians(a)), y - L * math.cos(math.radians(a)))
            c.new_path()
            smooth(c, [(x + dx - 3, y + 2), ((x + dx + tip[0]) / 2 - 2, (y + tip[1]) / 2), tip, ((x + dx + tip[0]) / 2 + 3, (y + tip[1]) / 2 + 1), (x + dx + 3, y + 2)], t=0.12)
            paint(c, self.YEL, self.OUT, 2.4)

    def front(self, c, p):
        place(c, p, self.S)
        for s in (-1, 1):
            self.foot(c, s * 13, -1 - p.tuck * 8, flip=s)
        self.wings(c, p, behind=True)
        c.new_path()
        ell(c, 0, -28, 31, 27)
        paint(c, self.YEL, self.OUT)
        c.new_path()
        ell(c, 0, -20, 18, 13)
        paint(c, lighter(self.YEL, 0.35), shade=0)
        c.save()
        head(c, p, 0, -50)
        self.face(c, p)
        c.restore()
        self.wings(c, p, behind=False)

    def wings(self, c, p, behind):
        for side, raise_ in ((-1, p.armL), (1, p.armR)):
            up = raise_ > 0.45 or (side == 1 and p.paw > 0)
            if behind and not up:
                continue
            if not behind and up:
                pass
            if behind:
                continue
            r = raise_
            if side == 1 and p.paw:
                r = 0.3 + 0.4 * p.paw
            if p.clap and raise_ < 0.2:
                r = 0.25
            self.wing(c, side * 27, -40, r, side, p.waveR if side == 1 else 0)

    def face(self, c, p):
        fx, fy = turned(p, 0.9)
        self.tuft(c, p, -fx * 0.2, -54)
        c.new_path()
        ell(c, 0, -26, 30, 28)
        paint(c, self.YEL, self.OUT)
        for s in (-1, 1):
            far = 1 - max(0, -s * p.tx) * 0.2
            eye(c, s * 13 * (1 - abs(p.tx) * 0.12) + fx, -30 + fy, 7.2, p, self.IRIS, self.OUT, self.YEL, far=far)
            blush(c, s * 22 + fx, -17 + fy, 5.5, 3.2, p.blush + 0.1)
        bx, by = fx * 1.2, -17 + fy - p.sniff
        m = p.mouth
        if m in ("open", "o"):
            c.new_path(); smooth(c, [(bx - 10, by - 2), (bx, by - 6), (bx + 10, by - 2), (bx, by + 1)]); paint(c, self.BEAK, self.OUT, 2.4)
            c.new_path(); smooth(c, [(bx - 8, by + 2), (bx + 8, by + 2), (bx, by + (9 if m == "open" else 6))]); paint(c, darker(self.BEAK, 0.1), self.OUT, 2.4)
        else:
            c.new_path(); ell(c, bx, by, 11, 5.8); paint(c, self.BEAK, self.OUT, 2.6)
            if m == "frown":
                c.new_path(); smooth(c, [(bx - 8, by + 1.5), (bx, by - 0.5), (bx + 8, by + 1.5)], closed=False); stroke(c, self.OUT, 1.6)
            else:
                c.new_path(); smooth(c, [(bx - 8, by - 0.5), (bx, by + 1.5), (bx + 8, by - 0.5)], closed=False); stroke(c, self.OUT, 1.6)
            c.new_path(); ell(c, bx - 3, by - 2.5, 3, 1.3); paint(c, (1, 1, 1), shade=0, alpha=0.45)

    def side(self, c, p):
        ph = p.phase
        bob = -abs(math.sin(ph)) * 3
        place(c, p.but(dy=p.dy + bob, rot=math.sin(ph) * 6), self.S)
        for off, near in ((math.pi, False), (0, True)):
            fx = math.sin(ph + off) * 10
            lift = max(0, math.cos(ph + off)) * 6
            if near:
                # body, tail tip, wing
                c.new_path()
                smooth(c, [(-28, -26), (-40, -44), (-30, -42), (-14, -50), (10, -50), (28, -38), (30, -22), (16, -8), (-14, -8)])
                paint(c, self.YEL, self.OUT)
                c.new_path(); ell(c, 6, -16, 16, 8); paint(c, lighter(self.YEL, 0.35), shade=0)
                c.save(); c.translate(-4, -36); c.rotate(math.radians(-8 + math.sin(ph * 2) * 12))
                c.new_path(); smooth(c, [(10, -8), (-6, -8), (-20, -2), (-8, 8), (8, 6)]); paint(c, self.WING, self.OUT)
                c.restore()
            c.new_path(); line(c, [(fx * 0.6, -10), (fx, -2 - lift)], self.BEAK if near else darker(self.BEAK, 0.12), 3.2)
            self.foot(c, fx + 3, -lift, near)
        c.save()
        c.translate(14 + p.hx, -60 + p.hy + math.sin(ph * 2) * 1)
        c.rotate(math.radians(p.tilt))
        self.tuft(c, p.but(droop=0.25 + 0.15 * math.sin(ph * 2)), -4, -22)
        c.new_path(); ell(c, 0, 0, 24, 23); paint(c, self.YEL, self.OUT)
        c.new_path(); smooth(c, [(16, 2), (30, -2), (40, 4), (30, 10), (16, 9)]); paint(c, self.BEAK, self.OUT, 2.6)
        c.new_path(); line(c, [(22, 5), (38, 5)], self.OUT, 1.6)
        eye(c, 9, -4, 6.6, p.but(px=0.8), self.IRIS, self.OUT, self.YEL, far=0.85)
        blush(c, 10, 8, 4.5, 2.8, p.blush + 0.1)
        c.restore()

    def carried(self, c, p):
        size, grip, a = self.S, (-7, -47), -6 - 22 * p.hang
        fold(c, p, self.YEL, self.OUT)
        held(c, self.side, upright(p, a, (27, -14), (14, -60), grip, size), grip, a, size)


ALL = [Fox(), Robot(), Crab(), Axolotl(), Duck()]

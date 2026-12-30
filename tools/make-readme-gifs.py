# Draws the README's animated GIFs from the same frames the website uses (docs/site/astra.webp, docs/site/pets/*.webp).
# Run from the repo: python3 tools/make-readme-gifs.py   (needs Pillow; writes docs/readme/*.gif)
import json, math, os, random
from PIL import Image, ImageDraw, ImageFont, ImageFilter
R = os.path.dirname(os.path.dirname(os.path.abspath(__file__)))
OUT = f"{R}/docs/readme"; os.makedirs(OUT, exist_ok=True)
CW, CH = 192, 208
A = dict(idle=0, wave=1, jump=2, sad=3, runR=4, runL=5, lick=6, yawn=7, sleep=8, petHead=9, petChinBack=10, bob=11, gaze=13)
FONT = "/usr/share/fonts/opentype/inter/"
def font(w, s): return ImageFont.truetype(FONT + {"b": "Inter-SemiBold.otf", "x": "InterDisplay-Bold.otf", "r": "Inter-Medium.otf"}[w] + "", s)
random.seed(7)

def atlas(path): return Image.open(path).convert("RGBA")
def cell(at, row, col):
    row += col // 8; col %= 8
    return at.crop((col * CW, row * CH, (col + 1) * CW, (row + 1) * CH))
def sized(im, h): return im.resize((round(im.width * h / im.height), round(h)), Image.LANCZOS)

BG_TOP, BG_BOT = (249, 232, 214), (253, 246, 238)
def card(w, h, radius=28):
    im = Image.new("RGBA", (w, h))
    d = ImageDraw.Draw(im)
    for y in range(h):
        t = y / h; d.line([(0, y), (w, y)], fill=tuple(round(BG_TOP[i] * (1 - t) + BG_BOT[i] * t) for i in range(3)) + (255,))
    mask = Image.new("L", (w, h), 0); ImageDraw.Draw(mask).rounded_rectangle([0, 0, w - 1, h - 1], radius, fill=255)
    im.putalpha(mask)
    return im
def shadow(im, cx, y, w):
    sh = Image.new("RGBA", im.size, (0, 0, 0, 0)); ImageDraw.Draw(sh).ellipse([cx - w / 2, y - 5, cx + w / 2, y + 5], fill=(120, 80, 50, 55))
    im.alpha_composite(sh.filter(ImageFilter.GaussianBlur(3)))

def save_gif(frames, name, ms):
    # One shared palette keeps the colors steady; the transparent corners use palette index 255.
    pal_src = Image.new("RGB", (frames[0].width, frames[0].height * 3))
    for i, f in enumerate(frames[:: max(1, len(frames) // 3)][:3]): pal_src.paste(f.convert("RGB"), (0, i * frames[0].height))
    pal = pal_src.quantize(colors=255, method=Image.Quantize.MEDIANCUT)
    out = []
    for f in frames:
        q = f.convert("RGB").quantize(palette=pal, dither=Image.Dither.NONE)
        a = f.getchannel("A").point(lambda v: 255 if v < 128 else 0)
        q.paste(255, mask=a)
        out.append(q)
    durs = ms if isinstance(ms, list) else [ms] * len(out)
    out[0].save(f"{OUT}/{name}", save_all=True, append_images=out[1:], duration=durs, loop=0, transparency=255, disposal=2, optimize=False)
    print(name, len(out), os.path.getsize(f"{OUT}/{name}") // 1024, "KB")

astra = atlas(f"{R}/docs/site/astra.webp")
pets = json.load(open(f"{R}/docs/pets/pets.json"))
roster = [("Astra", astra)] + [(p["name"], atlas(f"{R}/docs/site/pets/{pid}.webp")) for pid, p in pets.items()]

# ---------- 1. The lineup: everyone sitting, blinking and waving at their own pace ----------
W, H, PH = 1000, 250, 128
N = 48  # 100 ms frames
plans = []
for i, (name, at) in enumerate(roster):
    seq = [(A["idle"], 0)] * N
    b = random.randrange(4, N - 10); seq[b:b + 6] = [(A["idle"], c) for c in (1, 2, 3, 4, 5, 6)]
    w0 = (b + 14 + i * 5) % (N - 12); seq[w0:w0 + 10] = [(A["wave"], c) for c in (0, 1, 2, 3, 2, 3, 2, 1, 0, 0)]
    plans.append(seq)
frames = []
for t in range(N):
    im = card(W, H); d = ImageDraw.Draw(im)
    n = len(roster)
    for i, (name, at) in enumerate(roster):
        cx = (i + 0.5) / n * W; base = H - 52
        shadow(im, cx, base, PH * 0.62)
        p = sized(cell(at, *plans[i][t]), PH)
        im.alpha_composite(p, (round(cx - p.width / 2), base - p.height + 6))
        d.text((cx, base + 22), name, font=font("b", 17), fill=(90, 66, 50), anchor="mm")
    frames.append(im)
save_gif(frames, "pets.gif", 100)

# ---------- 2. Napping on a window: she trots over, hops up, curls up ----------
W, H, PH = 640, 320, 118
def desk():
    im = Image.new("RGBA", (W, H)); d = ImageDraw.Draw(im)
    for y in range(H):
        t = y / H; c1, c2 = (247, 206, 170), (236, 160, 140)
        d.line([(0, y), (W, y)], fill=tuple(round(c1[k] * (1 - t) + c2[k] * t) for k in range(3)) + (255,))
    d.rectangle([0, 0, W, 22], fill=(255, 250, 245, 255))
    d.text((14, 11), "Code Cat   File   Edit   View", font=font("r", 11), fill=(60, 50, 44), anchor="lm")
    d.text((W - 14, 11), "9:41", font=font("r", 11), fill=(60, 50, 44), anchor="rm")
    mask = Image.new("L", (W, H), 0); ImageDraw.Draw(mask).rounded_rectangle([0, 0, W - 1, H - 1], 22, fill=255)
    im.putalpha(mask)
    return im
WIN = (250, 150, 590, 290)  # left, top, right, bottom
def window(im):
    d = ImageDraw.Draw(im)
    l, t, r, b = WIN
    sh = Image.new("RGBA", im.size, (0, 0, 0, 0)); ImageDraw.Draw(sh).rounded_rectangle([l + 4, t + 8, r + 4, b + 10], 12, fill=(60, 30, 20, 70))
    im.alpha_composite(sh.filter(ImageFilter.GaussianBlur(8)))
    d.rounded_rectangle([l, t, r, b], 12, fill=(31, 29, 36))
    d.rounded_rectangle([l, t, r, t + 28], 12, fill=(236, 233, 229)); d.rectangle([l, t + 16, r, t + 28], fill=(236, 233, 229))
    for k, c in enumerate([(255, 95, 87), (254, 188, 46), (40, 200, 64)]): d.ellipse([l + 12 + k * 18, t + 9, l + 23 + k * 18, t + 20], fill=c)
    d.text((l + 76, t + 14), "cat.swift", font=font("b", 12), fill=(90, 84, 78), anchor="lm")
    code = [[("func ", (255, 143, 177)), ("pet", (143, 208, 255)), ("(_ cat: ", (233, 230, 240)), ("Cat", (255, 210, 122)), (") {", (233, 230, 240))],
            [("    cat.", (233, 230, 240)), ("purr", (143, 208, 255)), ("()", (233, 230, 240))],
            [("    cat.", (233, 230, 240)), ("curlUp", (143, 208, 255)), ("(on: .window)", (233, 230, 240))], [("}", (233, 230, 240))]]
    mono = ImageFont.truetype("/usr/share/fonts/truetype/dejavu/DejaVuSansMono.ttf", 13)
    for li, parts in enumerate(code):
        x = l + 16
        for txt, col in parts: d.text((x, t + 44 + li * 22), txt, font=mono, fill=col); x += d.textlength(txt, font=mono)
seq = []  # (row, col, x, y_feet) per frame, 80 ms each
floor_y, perch_y = H - 14, WIN[1] + 6
x = 40
seq += [(A["idle"], c, x, floor_y) for c in (0, 0, 0, 1, 2, 3, 4, 5, 6, 0, 0)]
target = 400
for k in range(26):
    x += (target - 40) / 26; seq.append((A["runR"], k % 8, x, floor_y))
for c in (0, 1): seq.append((A["jump"], c, x, floor_y))
for k in range(8):
    tt = (k + 1) / 8; y = floor_y + (perch_y - floor_y) * tt - math.sin(math.pi * tt) * 60
    seq.append((A["jump"], 2 if tt < 0.5 else 3, x, y))
seq += [(A["jump"], 4, x, perch_y)] + [(A["idle"], 0, x, perch_y)] * 6 + [(A["idle"], 2, x, perch_y)] * 3 + [(A["idle"], 0, x, perch_y)] * 3
seq += [(A["sleep"], c, x, perch_y) for c in range(8) for _ in (0, 1)]
seq += [(A["sleep"], 7, x, perch_y)] * 30
frames = []
for i, (row, col, cx, fy) in enumerate(seq):
    im = desk(); window(im)
    p = sized(cell(astra, row, col), PH)
    if fy == floor_y: shadow(im, cx, floor_y, PH * 0.6)
    im.alpha_composite(p, (round(cx - p.width / 2), round(fy - p.height * 0.9)))
    if row == A["sleep"] and col == 7:
        d = ImageDraw.Draw(im); k = i % 12
        for j in range(3):
            ph = (k + j * 4) % 12 / 12
            d.text((cx + 30 + ph * 18, fy - 50 - ph * 40), "z", font=font("x", 14 + j * 4), fill=(255, 255, 255, round(255 * (1 - ph))))
    frames.append(im)
save_gif(frames, "naps.gif", 80)

# ---------- 3. Little tricks: petting, music, a coding agent finishing, a call ----------
TW, H, PH = 230, 260, 128
phone = Image.open(f"{R}/Resources/phone.png").convert("RGBA")
def ph_frame(k): return phone.crop((k * 256, 0, (k + 1) * 256, 211))
labels = ["Pet her", "Bob to music", "Claude Code finished", "Take a call"]
N = 40
def trick(k, t):
    if k == 0: return (A["petHead"], [0, 1, 0, 1, 2, 3, 2, 3][(t // 3) % 8])
    if k == 1: return (A["bob"], (t * 2) % 16)
    if k == 2:
        s = t % 20
        return (A["jump"], s) if s < 5 else (A["jump"], s - 5) if s < 10 else (A["idle"], 0)
    return (A["gaze"], 6)
frames = []
for t in range(N):
    im = card(TW * 4 + 30, H); d = ImageDraw.Draw(im)
    for k in range(4):
        cx = 15 + TW * k + TW / 2 - (16 if k == 3 else 0); base = H - 56
        shadow(im, cx, base, PH * 0.6)
        p = sized(cell(astra, *trick(k, t)), PH)
        im.alpha_composite(p, (round(cx - p.width / 2), base - p.height + 6))
        if k == 0 and (t // 6) % 2 == 0: d.text((cx + 30, base - PH + 10 - (t % 6) * 3), "purr", font=font("b", 14), fill=(217, 119, 75))
        if k == 1:
            for j in range(2):
                ph = ((t + j * 10) % 20) / 20
                d.text((cx + 38 + j * 10, base - PH * 0.7 - ph * 40), "♪" if j else "♫", font=ImageFont.truetype("/usr/share/fonts/truetype/dejavu/DejaVuSans-Bold.ttf", 20), fill=(185, 93, 52, round(255 * (1 - ph))))
        if k == 2 and t % 20 < 16:
            pill = "Done"; pw = d.textlength(pill, font=font("b", 13)) + 22
            py = base - PH - 18
            d.rounded_rectangle([cx - pw / 2, py, cx + pw / 2, py + 22], 11, fill=(63, 154, 90)); d.text((cx, py + 11), pill, font=font("b", 13), fill=(255, 255, 255), anchor="mm")
        if k == 3:
            f = sized(ph_frame((t // 2) % 4), 52); im.alpha_composite(f, (round(cx + PH * 0.28), base - f.height + 4))
        d.text((15 + TW * k + TW / 2, H - 18), labels[k], font=font("b", 15), fill=(90, 66, 50), anchor="mm")
    frames.append(im)
save_gif(frames, "tricks.gif", 110)

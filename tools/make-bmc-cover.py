# Draws the Buy Me a Coffee cover from the app's art: python3 tools/make-bmc-cover.py . OUTDIR (writes bmc-cover.png and bmc-cover@2x.png)
import sys, math
from PIL import Image, ImageDraw, ImageFilter, ImageFont
R = sys.argv[1]; OUT = sys.argv[2]
S = 2; Wd, Ht = 1600 * S, 400 * S
W, H = 192, 208
sheet = Image.open(f"{R}/Resources/spritesheet.png").convert("RGBA")
mom = Image.open(f"{R}/Resources/moments.png").convert("RGBA")
icon = Image.open(f"{R}/Resources/AppIcon.icns"); icon.load(); icon = icon.convert("RGBA")
def cell(img, row, col): 
    c = img.crop((col * W, row * H, (col + 1) * W, (row + 1) * H)); return c.crop(c.getbbox())
def scaled(im, h):
    return im.resize((round(im.width * h / im.height), round(h)), Image.LANCZOS)

# Background: warm vertical gradient with a few soft glows.
bg = Image.new("RGB", (Wd, Ht))
top, bot = (248, 226, 204), (252, 244, 235)
d = ImageDraw.Draw(bg)
for y in range(Ht):
    t = y / Ht; d.line([(0, y), (Wd, y)], fill=tuple(round(top[i] * (1 - t) + bot[i] * t) for i in range(3)))
glow = Image.new("RGBA", (Wd, Ht), (0, 0, 0, 0)); g = ImageDraw.Draw(glow)
for cx, cy, r, a in [(800, 170, 360, 70), (180, 330, 220, 40), (1450, 90, 260, 45)]:
    g.ellipse([(cx - r) * S, (cy - r) * S, (cx + r) * S, (cy + r) * S], fill=(255, 250, 242, a))
bg = Image.alpha_composite(bg.convert("RGBA"), glow.filter(ImageFilter.GaussianBlur(70 * S)))

# A Mac menu bar along the top, with a little cat sitting in it at the right.
mb = Image.new("RGBA", (Wd, Ht), (0, 0, 0, 0)); m = ImageDraw.Draw(mb)
m.rectangle([0, 0, Wd, 26 * S], fill=(255, 255, 255, 120))
m.line([0, 26 * S, Wd, 26 * S], fill=(220, 200, 180, 160), width=S)
f_menu = ImageFont.truetype("/usr/share/fonts/opentype/inter/Inter-SemiBold.otf", 13 * S)
f_menu_r = ImageFont.truetype("/usr/share/fonts/opentype/inter/Inter-Medium.otf", 13 * S)
x = 24 * S
for i, word in enumerate(["Code Cat", "File", "Edit", "View", "Window", "Help"]):
    m.text((x, 6.5 * S), word, font=f_menu if i == 0 else f_menu_r, fill=(58, 42, 31, 230 if i == 0 else 170))
    x += m.textlength(word, font=f_menu if i == 0 else f_menu_r) + 22 * S
m.text((Wd - 110 * S, 6.5 * S), "Sun 9:41", font=f_menu_r, fill=(58, 42, 31, 170))
bg = Image.alpha_composite(bg, mb)
tiny = scaled(cell(sheet, 0, 0), 22 * S); bg.alpha_composite(tiny, (Wd - 146 * S, 2 * S))

def shadow(cx, y, w):
    sh = Image.new("RGBA", (Wd, Ht), (0, 0, 0, 0)); ImageDraw.Draw(sh).ellipse([cx - w / 2, y - w * 0.09, cx + w / 2, y + w * 0.09], fill=(120, 80, 50, 60))
    return sh.filter(ImageFilter.GaussianBlur(6 * S))
floor = 356 * S
def place(im, cx, h):
    global bg
    a = scaled(im, h * S)
    bg = Image.alpha_composite(bg, shadow(cx * S, floor, a.width * 0.8))
    bg.alpha_composite(a, (round(cx * S - a.width / 2), round(floor - a.height + 4 * S)))

# Yarn ball and its loose strand.
def yarn(cx, r):
    global bg
    lay = Image.new("RGBA", (Wd, Ht), (0, 0, 0, 0)); y = ImageDraw.Draw(lay)
    cy = floor / S - r
    y.line([((cx - 190) * S, (cy + r - 2) * S), ((cx - 80) * S, (cy + r - 6) * S), ((cx - 20) * S, (cy + 4) * S)], fill=(214, 84, 72, 255), width=3 * S, joint="curve")
    y.ellipse([(cx - r) * S, (cy - r) * S, (cx + r) * S, (cy + r) * S], fill=(238, 104, 92, 255))
    for k in range(6):
        a0 = k * 30
        y.arc([(cx - r * 0.9) * S, (cy - r * (0.3 + k * 0.11)) * S, (cx + r * 0.9) * S, (cy + r * (0.3 + k * 0.11)) * S], 200 + a0 % 40, 340, fill=(196, 70, 60, 255), width=int(2.2 * S))
    y.ellipse([(cx - r * 0.45) * S, (cy - r * 0.62) * S, (cx - r * 0.05) * S, (cy - r * 0.32) * S], fill=(255, 160, 150, 160))
    bg = Image.alpha_composite(bg, shadow(cx * S, floor, r * 2 * S))
    bg = Image.alpha_composite(bg, lay)

# Left: Aster chasing yarn. Right: waving, then napping.
place(cell(sheet, 1, 3), 285, 150)
yarn(420, 26)
place(cell(sheet, 3, 2), 1245, 168)
place(cell(mom, 2, 7), 1420, 92)
# Little z's over the napping one.
f_z = ImageFont.truetype("/usr/share/fonts/opentype/inter/InterDisplay-Bold.otf", 24 * S)
zd = ImageDraw.Draw(bg)
for i, (dx, dy, sz) in enumerate([(1450, 248, 20), (1474, 222, 26), (1502, 192, 32)]):
    zd.text((dx * S, dy * S), "z", font=ImageFont.truetype("/usr/share/fonts/opentype/inter/InterDisplay-Bold.otf", sz * S), fill=(122, 100, 82, 150 + i * 30))
# A fish treat by the waving one.
fl = Image.new("RGBA", (Wd, Ht), (0, 0, 0, 0)); fd = ImageDraw.Draw(fl)
fx, fy = 1150, floor / S - 12
fd.ellipse([(fx - 22) * S, (fy - 11) * S, (fx + 14) * S, (fy + 11) * S], fill=(232, 170, 98, 255))
fd.polygon([((fx + 10) * S, fy * S), ((fx + 28) * S, (fy - 12) * S), ((fx + 28) * S, (fy + 12) * S)], fill=(232, 170, 98, 255))
fd.ellipse([(fx - 15) * S, (fy - 4) * S, (fx - 10) * S, (fy + 1) * S], fill=(90, 60, 40, 255))
for k in (-3, 3): fd.arc([(fx - 4 + k) * S, (fy - 8) * S, (fx + 6 + k) * S, (fy + 8) * S], 300, 60, fill=(200, 140, 75, 255), width=2 * S)
bg = Image.alpha_composite(bg, shadow(fx * S, floor, 50 * S)); bg = Image.alpha_composite(bg, fl)

# Center: icon and wordmark, inside the middle that stays on phones.
f_big = ImageFont.truetype("/usr/share/fonts/opentype/inter/InterDisplay-Black.otf", 104 * S)
f_tag = ImageFont.truetype("/usr/share/fonts/opentype/inter/Inter-SemiBold.otf", 30 * S)
d = ImageDraw.Draw(bg)
title, tag = "Code Cat", "A pet that lives on your Mac"
tw = d.textlength(title, font=f_big); ic = scaled(icon, 118 * S)
gap = 26 * S; total = ic.width + gap + tw
x0 = (Wd - total) / 2; ty = 128 * S
ish = Image.new("RGBA", (Wd, Ht), (0, 0, 0, 0)); ImageDraw.Draw(ish).rounded_rectangle([x0 + 8 * S, ty + 14 * S, x0 + ic.width - 8 * S, ty + ic.height + 6 * S], 26 * S, fill=(120, 70, 40, 70))
bg = Image.alpha_composite(bg, ish.filter(ImageFilter.GaussianBlur(10 * S)))
bg.alpha_composite(ic, (round(x0), round(ty)))
d = ImageDraw.Draw(bg)
d.text((x0 + ic.width + gap, ty + ic.height / 2), title, font=f_big, fill=(58, 42, 31), anchor="lm")
d.text((Wd / 2, ty + ic.height + 34 * S), tag, font=f_tag, fill=(122, 100, 82), anchor="mt")
# A small coral pill under it.
f_pill = ImageFont.truetype("/usr/share/fonts/opentype/inter/Inter-Bold.otf", 18 * S) if False else ImageFont.truetype("/usr/share/fonts/opentype/inter/Inter-SemiBold.otf", 18 * S)
pill = "Free for Mac  ·  Fueled by cat treats"
pw = d.textlength(pill, font=f_pill) + 40 * S; py = ty + ic.height + 88 * S
d.rounded_rectangle([Wd / 2 - pw / 2, py, Wd / 2 + pw / 2, py + 36 * S], 18 * S, fill=(217, 119, 75))
d.text((Wd / 2, py + 18 * S), pill, font=f_pill, fill=(255, 255, 255), anchor="mm")

bg = bg.convert("RGB")
bg.save(f"{OUT}/bmc-cover@2x.png", optimize=True)
bg.resize((1600, 400), Image.LANCZOS).save(f"{OUT}/bmc-cover.png", optimize=True)

#!/usr/bin/env python3
"""Draws Resources/menubar.png, the menu bar icon: the logo's leaping cat and the cursor she's after, in one color.
macOS tints it (it's a template image), so only its transparency counts. Needs Pillow. Run it from the repository's folder."""
from PIL import Image, ImageChops, ImageDraw, ImageFilter

W, H, K = 21, 18, 40  # points, and pixels a point while drawing
art = Image.open("Resources/aster-leaping.png").convert("RGBA")
size = round(16.4 * K)
cat = art.resize((round(size * art.width / art.height), size), Image.LANCZOS).getchannel("A").point(lambda a: 255 if a > 128 else 0)
u = size / 400  # one pixel of the original art
d = ImageDraw.Draw(cat)
d.ellipse([c * u for c in (248, 112, 298, 166)], fill=0)                                     # her eye
d.line([(x * u, y * u) for x, y in ((186, 176), (212, 202), (256, 214), (300, 208), (334, 180))], fill=0, width=round(17 * u), joint="curve")  # chin, off her body
mask = Image.new("L", (W * K, H * K), 0)
mask.paste(cat, (0, H * K - size))
# The cursor, pointing up and away like in the logo.
tip, s = (20.8, 0.3), 6.2
arrow = [(0, 0), (-1, .12), (-.70, .36), (-.98, .62), (-.72, .88), (-.45, .60), (-.24, .92)]
pts = [((tip[0] + x * s) * K, (tip[1] + y * s) * K) for x, y in arrow]
ink = Image.new("L", mask.size, 0); ImageDraw.Draw(ink).polygon(pts, fill=255)
gap = ink.filter(ImageFilter.MaxFilter(2 * round(.9 * K / 2) + 1))
mask = ImageChops.lighter(ImageChops.subtract(mask, gap), ink)
small = mask.resize((W * 4, H * 4), Image.LANCZOS)
out = Image.new("RGBA", small.size, (0, 0, 0, 0)); out.putalpha(small)
out.save("Resources/menubar.png")

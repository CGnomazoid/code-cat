#!/usr/bin/env python3
"""Makes every picture of the brand the Mac app uses, from the kit in tools/brand/.

    python3 tools/make-brand-art.py

Writes Resources/Assets.car (the layered icon, light and dark, for macOS 26), Resources/AppIcon.icns (the same icon flat,
for the DMG and anything that reads an .icns), Resources/astra-leaping.png, Resources/leaping-cursor.png and the Claude Code
plugin's icon. Then run dmg/make-background.py for the DMG window. Commit what they write: build.sh only copies it.
Needs Pillow and Xcode 26 or later (for actool).
"""
import io, os, shutil, subprocess, tempfile
from PIL import Image, ImageCms, ImageFilter

R = os.path.dirname(os.path.dirname(os.path.abspath(__file__)))
BRAND, OUT = os.path.join(R, "tools", "brand"), os.path.join(R, "Resources")
ICON = os.path.join(BRAND, "AppIcon.icon")
ICTOOL = subprocess.check_output(["xcode-select", "-p"], text=True).strip() + "/../Applications/Icon Composer.app/Contents/Executables/ictool"


def render(px, look="Default"):
    """The icon as macOS draws it, on the usual canvas: 824 of 1024 across, with a soft shadow under it."""
    with tempfile.TemporaryDirectory() as t:
        f = os.path.join(t, "i.png")
        subprocess.run([ICTOOL, ICON, "--export-image", "--output-file", f, "--platform", "macOS", "--rendition", look,
                        "--width", "1024", "--height", "1024", "--scale", "1"], check=True, stdout=subprocess.DEVNULL)
        art = Image.open(f)
        # ictool writes Display P3. Everything here is saved as sRGB, or the colors come out dull.
        if art.info.get("icc_profile"):
            art = ImageCms.profileToProfile(art, ImageCms.ImageCmsProfile(io.BytesIO(art.info["icc_profile"])), ImageCms.createProfile("sRGB"))
        art = art.convert("RGBA")
    art = art.crop(art.getchannel("A").point(lambda a: 255 * (a > 127)).getbbox()).resize((824, 824), Image.LANCZOS)
    shade = Image.new("L", (1024, 1024))
    shade.paste(art.getchannel("A").point(lambda a: a * 3 // 10), (100, 110))
    canvas = Image.new("RGBA", (1024, 1024), (0, 0, 0, 0))
    canvas.putalpha(shade.filter(ImageFilter.GaussianBlur(10)))
    canvas.alpha_composite(art, (100, 100))
    return canvas.resize((px, px), Image.LANCZOS)


def small(name, height, to):
    im = Image.open(os.path.join(BRAND, name)).convert("RGBA")
    im.resize((round(im.width * height / im.height), height), Image.LANCZOS).save(os.path.join(OUT, to), optimize=True)


if __name__ == "__main__":
    with tempfile.TemporaryDirectory() as t:
        subprocess.run(["xcrun", "actool", ICON, "--compile", t, "--app-icon", "AppIcon", "--platform", "macosx", "--minimum-deployment-target", "26.0",
                        "--target-device", "mac", "--output-partial-info-plist", os.path.join(t, "p.plist"), "--output-format", "human-readable-text"], check=True)
        shutil.copy(os.path.join(t, "Assets.car"), OUT)
        big, s = render(1024), os.path.join(t, "AppIcon.iconset")
        os.mkdir(s)
        for n in (16, 32, 128, 256, 512):
            big.resize((n, n), Image.LANCZOS).save(f"{s}/icon_{n}x{n}.png")
            big.resize((n * 2, n * 2), Image.LANCZOS).save(f"{s}/icon_{n}x{n}@2x.png")
        subprocess.run(["iconutil", "-c", "icns", s, "-o", os.path.join(OUT, "AppIcon.icns")], check=True)
    big.resize((512, 512), Image.LANCZOS).save(os.path.join(R, "claude-code-plugin", ".claude-plugin", "icon.png"), optimize=True)
    small("astra-leaping.png", 400, "astra-leaping.png")
    small("cursor-speed-lines.png", 120, "leaping-cursor.png")
    print("Done")

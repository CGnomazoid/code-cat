#!/bin/zsh
# ./make-dmg.sh   build "Code Cat.dmg", ready to drag into Applications
# The window's numbered steps are drawn by dmg/make-background.py; edit the words there.
set -e
cd "$(dirname "$0")"
V="Code Cat"; T=$(mktemp -d); trap 'hdiutil detach "/Volumes/$V" -quiet 2>/dev/null; rm -rf "$T"' EXIT
[[ -e "/Volumes/$V" ]] && { echo "Eject the open Code Cat disk first."; exit 1; }
# Signed with "Code Cat Signing" when this Mac has it (ad hoc otherwise, as on GitHub), never with an
# Apple Development certificate, which would put its owner's name in every copy.
CODECAT_NO_DEV_CERT=1 OUT="$T/disk" ./build.sh
mkdir "$T/disk/.background"
tiffutil -cathidpicheck dmg/background.png dmg/background@2x.png -out "$T/disk/.background/background.tiff" >/dev/null
ln -s /Applications "$T/disk/Applications"
# The mounted disk shows Code Cat's icon instead of the plain drive.
cp Resources/AppIcon.icns "$T/disk/.VolumeIcon.icns"
hdiutil create -quiet -volname "$V" -srcfolder "$T/disk" -fs HFS+ -format UDRW "$T/rw.dmg"
hdiutil attach -quiet -noautoopen "$T/rw.dmg"
# Tells Finder the disk has its own icon. SetFile comes with Xcode; the raw flag (kHasCustomIcon) works without it.
SetFile -a C "/Volumes/$V" 2>/dev/null ||
  xattr -wx com.apple.FinderInfo 0000000000000000040000000000000000000000000000000000000000000000 "/Volumes/$V"
osascript <<'A'
tell application "Finder" to tell disk "Code Cat"
  open
  tell container window
    set current view to icon view
    set toolbar visible to false
    set statusbar visible to false
    set pathbar visible to false
    set bounds to {300, 200, 960, 680}
  end tell
  set o to icon view options of container window
  set arrangement of o to not arranged
  set icon size of o to 112
  set text size of o to 13
  set background picture of o to file ".background:background.tiff"
  set position of item "Code Cat.app" to {150, 262}
  set position of item "Applications" to {510, 262}
  close
  open
  delay 1
  close
end tell
A
sync; hdiutil detach -quiet "/Volumes/$V"
rm -f "$V.dmg"; hdiutil convert -quiet "$T/rw.dmg" -format UDZO -imagekey zlib-level=9 -o "$V.dmg"
# The .dmg file itself gets the icon too, on this Mac. It's kept outside the file's data, so a download
# from GitHub shows the plain icon; the disk icon above still shows once it's open.
osascript -l JavaScript - "$PWD/$V.dmg" "$PWD/Resources/AppIcon.icns" >/dev/null <<'J' || echo "Couldn't set the .dmg file's icon (the disk icon is still set)."
function run(a) { ObjC.import("AppKit")
  const img = $.NSImage.alloc.initWithContentsOfFile(a[1])
  if (!$.NSWorkspace.sharedWorkspace.setIconForFileOptions(img, a[0], 0)) throw new Error("setIcon failed") }
J
echo "Built $PWD/$V.dmg ($(du -h "$V.dmg" | cut -f1 | tr -d ' '))"

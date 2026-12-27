#!/bin/zsh
# ./make-dmg.sh   build "Code Cat.dmg", ready to drag into Applications
# The window's numbered steps are drawn by dmg/make-background.py; edit the words there.
set -e
cd "$(dirname "$0")"
V="Code Cat"; T=$(mktemp -d); trap 'hdiutil detach "/Volumes/$V" -quiet 2>/dev/null; rm -rf "$T"' EXIT
[[ -e "/Volumes/$V" ]] && { echo "Eject the open Code Cat disk first."; exit 1; }
# Signed without a name: a development certificate would put its owner's name in every copy.
# Set SIGN to a "Developer ID Application" identity once there is one, then notarize the result.
SIGN="${SIGN:--}" OUT="$T/disk" ./build.sh
mkdir "$T/disk/.background"
tiffutil -cathidpicheck dmg/background.png dmg/background@2x.png -out "$T/disk/.background/background.tiff" >/dev/null
ln -s /Applications "$T/disk/Applications"
hdiutil create -quiet -volname "$V" -srcfolder "$T/disk" -fs HFS+ -format UDRW "$T/rw.dmg"
hdiutil attach -quiet -noautoopen "$T/rw.dmg"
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
echo "Built $PWD/$V.dmg ($(du -h "$V.dmg" | cut -f1 | tr -d ' '))"

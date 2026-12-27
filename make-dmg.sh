#!/bin/zsh
# ./make-dmg.sh   build "Code Cat.dmg", ready to drag into Applications
# The window's numbered steps are drawn by dmg/make-background.py; edit the words there.
set -e
cd "$(dirname "$0")"
# 4 steps in build.sh, then 5 here.
export CC_STEPS=9 CC_STEP=0
source tools/progress.sh
V="Code Cat"; T=$(mktemp -d); MNT=""
# Ejects a disk, trying a few times since Finder can hold on to it for a moment, then forcing it.
eject() {
  local i; for i in 1 2 3 4 5; do hdiutil detach "$1" -quiet 2>/dev/null && return 0; sleep 1; done
  hdiutil detach "$1" -force -quiet 2>/dev/null
}
trap '[[ -n "$MNT" ]] && eject "$MNT"; rm -rf "$T"' EXIT
# A Code Cat disk left open (from testing the last DMG, or a build that stopped halfway) would take
# the name, so this build's disk would mount as "Code Cat 1". Eject any first.
for m in /Volumes/"$V"(N) /Volumes/"$V "<->(N); do
  mount | grep -qF " on $m (" || continue
  eject "$m" && say "Ejected the open $(basename "$m") disk first." || { say "Couldn't eject $m. Eject it in Finder, then build again."; exit 1; }
done
# Signed with "Code Cat Signing" when this Mac has it (ad hoc otherwise, as on GitHub), never with an
# Apple Development certificate, which would put its owner's name in every copy.
CC_NESTED=1 CODECAT_NO_DEV_CERT=1 OUT="$T/disk" ./build.sh
CC_STEP=4
step "Laying out the disk"
mkdir "$T/disk/.background"
run tiffutil -cathidpicheck dmg/background.png dmg/background@2x.png -out "$T/disk/.background/background.tiff"
ln -s /Applications "$T/disk/Applications"
# The mounted disk shows Code Cat's icon instead of the plain drive.
cp Resources/AppIcon.icns "$T/disk/.VolumeIcon.icns"
step "Creating the disk image"
run hdiutil create -quiet -volname "$V" -srcfolder "$T/disk" -fs HFS+ -format UDRW "$T/rw.dmg"
# Where it actually mounted, read from hdiutil rather than assumed.
MNT=$(hdiutil attach -noautoopen "$T/rw.dmg" | awk -F'\t' '/\/Volumes\//{print $NF; exit}')
[[ -d "$MNT" ]] || { say "The new disk image didn't mount."; exit 1; }
step "Arranging the window"
# Tells Finder the disk has its own icon. SetFile comes with Xcode; the raw flag (kHasCustomIcon) works without it.
SetFile -a C "$MNT" 2>/dev/null ||
  run xattr -wx com.apple.FinderInfo 0000000000000000040000000000000000000000000000000000000000000000 "$MNT"
run osascript <<'A'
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
sync; eject "$MNT" || { say "Couldn't eject the new disk image."; exit 1; }; MNT=""
step "Compressing"
rm -f "$V.dmg"; run hdiutil convert -quiet "$T/rw.dmg" -format UDZO -imagekey zlib-level=9 -o "$V.dmg"
step "Setting the file's icon"
# The .dmg file itself gets the icon too, on this Mac. It's kept outside the file's data, so a download
# from GitHub shows the plain icon; the disk icon above still shows once it's open.
osascript -l JavaScript - "$PWD/$V.dmg" "$PWD/Resources/AppIcon.icns" >/dev/null 2>&1 <<'J' || say "Couldn't set the .dmg file's icon (the disk icon is still set)."
function run(a) { ObjC.import("AppKit")
  const img = $.NSImage.alloc.initWithContentsOfFile(a[1])
  if (!$.NSWorkspace.sharedWorkspace.setIconForFileOptions(img, a[0], 0)) throw new Error("setIcon failed") }
J
finish "Built $PWD/$V.dmg ($(du -h "$V.dmg" | cut -f1 | tr -d ' '))"

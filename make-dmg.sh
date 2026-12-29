#!/bin/zsh
# ./make-dmg.sh   build "Code Cat.dmg", ready to drag into Applications
# The window's numbered steps are drawn by dmg/make-background.py; edit the words there.
set -e
cd "$(dirname "$0")"
# 4 steps in build.sh, then 5 here, plus signing and notarizing the disk with a Developer ID (see below).
export CC_STEPS=9 CC_STEP=0
source tools/progress.sh
source tools/notarize.sh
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
# Signed with a Developer ID Application certificate when this Mac (or the GitHub run) has one, ad hoc
# otherwise, and never with an Apple Development certificate, which is only meant for your own Mac.
CC_NESTED=1 CODECAT_NO_DEV_CERT=1 CODECAT_DISTRIBUTE=1 OUT="$T/disk" ./build.sh
CC_STEP=4
APP="$T/disk/Code Cat.app"
# Developer ID copies are notarized: Apple checks them, and macOS opens them without the "can't be checked"
# warning. Notarizing needs a way to sign in to Apple (tools/notarize.sh). CODECAT_NOTARIZE=0 skips it for a
# quick local DMG; CODECAT_REQUIRE_NOTARIZE=1 (GitHub releases) stops the build rather than ship without it.
DEVID=""; NOTARIZE=""
codesign -dv --verbose=2 "$APP" 2>&1 | grep -q '^Authority=Developer ID Application: ' && DEVID=1
if [[ -n $DEVID && $CODECAT_NOTARIZE != 0 ]]; then
  if notary_ready; then NOTARIZE=1
  elif [[ -n $CODECAT_REQUIRE_NOTARIZE ]]; then say "Signed with Developer ID, but there's no way to sign in to Apple's notary service. See SIGNING.md."; exit 1
  else say "Note: not notarized (no notary credentials; see SIGNING.md). Fine for testing, but downloads would be blocked."
  fi
elif [[ -z $DEVID && -n $CODECAT_REQUIRE_NOTARIZE ]]; then
  say "This build had to be notarized, but it isn't signed with a Developer ID certificate."; exit 1
fi
[[ -n $DEVID ]] && (( CC_STEPS += 1 ))
[[ -n $NOTARIZE ]] && (( CC_STEPS += 2 ))
if [[ -n $NOTARIZE ]]; then
  step "Notarizing the app with Apple"
  # The app gets its own ticket stapled in, so it opens without asking Apple even when it's offline or
  # copied off the disk. The disk image gets one too, below.
  run ditto -c -k --keepParent "$APP" "$T/app.zip"
  notarize "$T/app.zip" || exit 1
  run xcrun stapler staple "$APP"
  rm -f "$T/app.zip"
fi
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
# Finder can take a moment to notice a disk that has just mounted ("Can't get disk", -1728), so wait for it,
# up to 30 seconds, and ask for the name it really mounted under.
run osascript - "${MNT:t}" <<'A'
on run argv
set diskName to item 1 of argv
tell application "Finder"
  repeat 60 times
    if exists disk diskName then exit repeat
    delay 0.5
  end repeat
end tell
tell application "Finder" to tell disk diskName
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
end run
A
sync; eject "$MNT" || { say "Couldn't eject the new disk image."; exit 1; }; MNT=""
step "Compressing"
rm -f "$V.dmg"; run hdiutil convert -quiet "$T/rw.dmg" -format UDZO -imagekey zlib-level=9 -o "$V.dmg"
if [[ -n $DEVID ]]; then
  step "Signing the disk image"
  # The same certificate as the app, by fingerprint, so an old certificate with the same name can't get in the way.
  (cd "$T" && codesign -d --extract-certificates=leaf "$APP" 2>/dev/null)
  DMGID=$(openssl x509 -inform der -in "$T/leaf0" -noout -fingerprint -sha1 | sed 's/.*=//; s/://g')
  run codesign --force --sign "$DMGID" --timestamp "$V.dmg"
fi
if [[ -n $NOTARIZE ]]; then
  step "Notarizing the disk image with Apple"
  notarize "$PWD/$V.dmg" || exit 1
  run xcrun stapler staple "$V.dmg"
  run xcrun stapler validate "$V.dmg"
  # The same check macOS makes when someone opens the download.
  run spctl --assess --type open --context context:primary-signature "$V.dmg"  # no -v: it would print the certificate holder's name
fi
step "Setting the file's icon"
# The .dmg file itself gets the icon too, on this Mac. It's kept outside the file's data, so a download
# from GitHub shows the plain icon; the disk icon above still shows once it's open.
osascript -l JavaScript - "$PWD/$V.dmg" "$PWD/Resources/AppIcon.icns" >/dev/null 2>&1 <<'J' || say "Couldn't set the .dmg file's icon (the disk icon is still set)."
function run(a) { ObjC.import("AppKit")
  const img = $.NSImage.alloc.initWithContentsOfFile(a[1])
  if (!$.NSWorkspace.sharedWorkspace.setIconForFileOptions(img, a[0], 0)) throw new Error("setIcon failed") }
J
HOW="not signed with Developer ID"; [[ -n $DEVID ]] && HOW="signed with Developer ID"; [[ -n $NOTARIZE ]] && HOW+=", notarized and stapled"
finish "Built $PWD/$V.dmg ($(du -h "$V.dmg" | cut -f1 | tr -d ' '), $HOW)"

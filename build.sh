#!/bin/zsh
# ./build.sh            build "Code Cat.app"
# ./build.sh check DIR [AUDIO]  build, run every part of --check with pictures in DIR, transcribe AUDIO. For small changes use ./check.sh
set -e
cd "$(dirname "$0")"
[[ -n "$CC_NESTED" ]] || { export CC_STEPS=4 CC_STEP=0; }
source tools/progress.sh
# Put together in a hidden folder and moved into place once it's whole. Finder keeps the icon it first sees,
# and an app that's still empty while it compiles has a blank one.
DONE="${OUT:+$OUT/}Code Cat.app"
mkdir -p "${OUT:-.}"  # make-dmg.sh asks for a folder that isn't there yet
STAGE=$(mktemp -d "${OUT:-.}/.building.XXXXXX"); SRC=$(mktemp -d); trap 'rm -rf "$SRC" "$STAGE"' EXIT
APP="$STAGE/Code Cat.app"
A="$APP/Contents"
mkdir -p "$A/MacOS" "$A/Resources"
step "Compiling Code Cat"
run ./tools/tinyasr/tinyasr.sh "$A" "$SRC"
run bash tools/blood-browser.sh "$A"
fluid="$HOME/Library/Caches/Code Cat/FluidAudio/07346bf506b60968f88054d58d21e2e0fd66417a"
run bash tools/fluidaudio.sh "$fluid" "$A"
objects="$fluid/.build-tts/release"
# Compiled from a copy, so saving a file mid-build is harmless.
cp Sources/*.swift "$SRC/"
run nice -n 19 swiftc -O -swift-version 5 -target arm64-apple-macos26.0 \
  -I "$SRC" "$SRC/libtinyasr.a" -import-objc-header "$SRC/tinyasr.h" \
  -I "$objects" -I "$fluid/Sources/FastClusterWrapper/include" -I "$fluid/Sources/MachTaskSelfWrapper/include" \
  "$objects"/*.o -lc++ \
  "$SRC"/*.swift -o "$A/MacOS/CodeCat"
step "Copying art and pets"
copy_resources() {
  cp -R Resources/* "$A/Resources/"  # -R for the assistant-icons folder
  # The other pets that come with her, each unpacked into its own folder: pet.json, its sheet and its thoughts.
  mkdir -p "$A/Resources/Pets"
  for f in pets/*.codepet(N); do ditto -x -k "$f" "$A/Resources/Pets/"; done
  find "$A/Resources/Pets" -name "How to add this pet.txt" -delete
}
run copy_resources
step "Writing the app's details"
cat > "$A/Info.plist" <<'P'
<?xml version="1.0" encoding="UTF-8"?>
<!DOCTYPE plist PUBLIC "-//Apple//DTD PLIST 1.0//EN" "http://www.apple.com/DTDs/PropertyList-1.0.dtd">
<plist version="1.0"><dict>
<key>CFBundleIdentifier</key><string>local.codecat</string>
<key>CFBundleName</key><string>Code Cat</string>
<key>CFBundleExecutable</key><string>CodeCat</string>
<key>CFBundleIconFile</key><string>AppIcon</string>
<key>CFBundleIconName</key><string>AppIcon</string>
<key>CFBundlePackageType</key><string>APPL</string>
<key>CFBundleShortVersionString</key><string>1.0</string>
<key>CFBundleVersion</key><string>1</string>
<key>LSMinimumSystemVersion</key><string>26.0</string>
<key>NSAppTransportSecurity</key><dict><key>NSAllowsLocalNetworking</key><true/></dict>
<key>NSLocalNetworkUsageDescription</key><string>Code Cat uses this only if you connect it to a model on another computer in your home.</string>
<key>LSUIElement</key><true/>
<key>CFBundleURLTypes</key><array><dict><key>CFBundleURLName</key><string>local.codecat</string><key>CFBundleURLSchemes</key><array><string>code-cat</string></array></dict></array>
<key>UTExportedTypeDeclarations</key><array><dict>
<key>UTTypeIdentifier</key><string>io.github.cgnomazoid.codepet</string><key>UTTypeDescription</key><string>Code Cat Pet</string>
<key>UTTypeConformsTo</key><array><string>public.data</string></array>
<key>UTTypeTagSpecification</key><dict><key>public.filename-extension</key><array><string>codepet</string></array></dict>
</dict></array>
<key>CFBundleDocumentTypes</key><array><dict>
<key>CFBundleTypeName</key><string>Code Cat Pet</string><key>CFBundleTypeRole</key><string>Viewer</string><key>LSHandlerRank</key><string>Owner</string>
<key>LSItemContentTypes</key><array><string>io.github.cgnomazoid.codepet</string></array>
</dict></array>
<key>NSAudioCaptureUsageDescription</key><string>Code Cat listens to your music app only to follow the beat and how loud it gets, so your pet can bob along. Nothing is recorded.</string>
<key>NSMicrophoneUsageDescription</key><string>Code Cat listens only while you dictate. Your speech is turned into text on this Mac.</string>
<key>NSAppleEventsUsageDescription</key><string>Code Cat asks your music app to shuffle only when you press Demo next to Bob along when music plays. With Browse along with you on, it asks your browser only for the address of the page in front, so your pet can browse the same site on its phone. With Do things on your Mac on, it asks System Events to switch Dark or Light Mode, Music to play, pause or skip, and Notes to save a note, only when you ask.</string>
<key>NSDownloadsFolderUsageDescription</key><string>Code Cat looks in Downloads only when you ask your pet to tell you when a download finishes, or say yes to a Terminal command that looks there.</string>
<key>NSDesktopFolderUsageDescription</key><string>Code Cat looks on your Desktop only when you say yes to a Terminal command that looks there.</string>
<key>NSDocumentsFolderUsageDescription</key><string>Code Cat looks in Documents only when you say yes to a Terminal command that looks there.</string>
<key>NSAppleMusicUsageDescription</key><string>With Do things on your Mac on, Code Cat plays songs from Apple Music when you ask your pet for one that isn't in your library.</string>
</dict></plist>
P
# MusicKit only works under a bundle ID registered with the MusicKit App Service (see MUSICKIT.md).
# Try it with: BUNDLE_ID=com.cgnomazoid.codecat ./build.sh   (a different ID starts with fresh settings)
[[ -n "$BUNDLE_ID" ]] && run plutil -replace CFBundleIdentifier -string "$BUNDLE_ID" "$A/Info.plist"
# Releases set VERSION and BUILD. Builds made here take the newest release's number (build 1), so Settings
# shows the real version and only offers an update when there's a newer one.
[[ -z "$VERSION" ]] && GIT_TERMINAL_PROMPT=0 git fetch -q --tags origin 2>/dev/null || true  # release tags live on main
TAGGED=$(git tag --list 'v[0-9]*' --sort=-v:refname 2>/dev/null | head -n 1)
TAGGED=${TAGGED#v}
[[ -z "$TAGGED" ]] && TAGGED=1.0
run plutil -replace CFBundleShortVersionString -string "${VERSION:-$TAGGED}" "$A/Info.plist"
run plutil -replace CFBundleVersion -string "${BUILD:-1}" "$A/Info.plist"
# Which commit this is, so release.sh can tell a build of main from anything else ("-dirty": uncommitted changes).
COMMIT=$(git rev-parse HEAD 2>/dev/null || true)
[[ -n "$COMMIT" ]] && { git diff --quiet HEAD -- 2>/dev/null || COMMIT+="-dirty"; run plutil -insert CodeCatCommit -string "$COMMIT" "$A/Info.plist"; }
# Turns on the Dev tab. Never in releases or on main.
BRANCH=$(git rev-parse --abbrev-ref HEAD 2>/dev/null || true)
if [[ -z "$VERSION" && -n "$BRANCH" && "$BRANCH" != main && "$BRANCH" != HEAD ]]; then
  run plutil -insert CodeCatBranch -string "$BRANCH $(git rev-parse --short HEAD)" "$A/Info.plist"
fi
# Signing. Releases are signed with a Developer ID Application certificate, which is what Apple's notary
# service (make-dmg.sh) needs, and which macOS also ties Code Cat's permissions to, so they survive updates.
# Picks, in order: CODECAT_SIGN_ID if set (a name, part of one, or a fingerprint; "-" for ad hoc), then a
# Developer ID Application certificate, then a self-signed "Code Cat Signing" (handy for contributors who
# want to keep permissions between their own builds), then ad hoc. Ad-hoc builds work fine; macOS just
# asks for permissions again after each one. See SIGNING.md.
step "Signing"
WANT=${CODECAT_SIGN_ID:-$SIGN}
ID=""; KIND=""
if [[ "$WANT" == - ]]; then
  ID=-; KIND="ad hoc"
elif [[ -n "$WANT" ]]; then
  # Signed by fingerprint, so two certificates with the same name can't make codesign refuse.
  ID=$(security find-identity -p codesigning 2>/dev/null | awk -v w="$WANT" 'index($0, w) {print $2; exit}')
  [[ -z "$ID" ]] && { say "No signing certificate in your keychain matches CODECAT_SIGN_ID=\"$WANT\"."; exit 1; }
  KIND="with $WANT"
else
  # -v: only ones that are valid right now, so an expired certificate from an old membership is skipped.
  DEVIDS=$(security find-identity -v -p codesigning 2>/dev/null | grep -F '"Developer ID Application: ' || true)
  if [[ -n "$DEVIDS" ]]; then
    ID=$(print -r -- "$DEVIDS" | awk '{print $2; exit}')
    KIND="with Developer ID"
    (( $(print -r -- "$DEVIDS" | wc -l) > 1 )) && say "Note: more than one Developer ID certificate; using the first. Set CODECAT_SIGN_ID to pick."
  else
    ID=$(security find-identity -p codesigning 2>/dev/null | awk '/"Code Cat Signing"/ {print $2; exit}')
    [[ -n "$ID" ]] && KIND="with Code Cat Signing"
  fi
  if [[ -z "$ID" && -z "$CODECAT_NO_DEV_CERT" ]]; then
    # An Apple Development certificate is fine on your own Mac; make-dmg.sh never uses one.
    ID=$(security find-identity -v -p codesigning 2>/dev/null | awk '/"Apple Development: /{print $2; exit}')
    [[ -n "$ID" ]] && KIND="with your Apple Development certificate"
  fi
  if [[ -z "$ID" ]]; then
    ID=-; KIND="ad hoc"
    say "Note: no signing certificate in your keychain, so this build is signed ad hoc. It works the same,"
    say "      but macOS asks for Code Cat's permissions again after each build. See SIGNING.md."
  fi
fi
# The hardened runtime (required for notarization) is on for every build, so what you test is what ships.
# Copies going out (make-dmg.sh sets CODECAT_DISTRIBUTE) get Apple's secure timestamp, which notarization
# also requires; everyday builds skip it so they work offline.
TS=--timestamp=none
[[ -n "$CODECAT_DISTRIBUTE" && "$ID" != - ]] && TS=--timestamp
run codesign --force --sign "$ID" --options runtime $TS "$A/Helpers/blood-browser"
run codesign --force --sign "$ID" --options runtime --entitlements CodeCat.entitlements $TS "$APP"
say "Signed $KIND."
rm -rf "$DONE" && mv "$APP" "$DONE" && touch "$DONE"
APP="$DONE"; A="$APP/Contents"
[[ -n "$CC_NESTED" ]] && exit 0
finish "Built $APP"
[[ "$1" == check ]] && { mkdir -p "$2"; "$A/MacOS/CodeCat" --check "${2:a}" ${3:+"${3:a}"}; }
exit 0

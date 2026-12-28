#!/bin/zsh
# ./build.sh            build "Code Cat.app"
# ./build.sh check DIR [AUDIO]  build, draw each state to PNGs in DIR, transcribe AUDIO
set -e
cd "$(dirname "$0")"
[[ -n "$CC_NESTED" ]] || { export CC_STEPS=4 CC_STEP=0; }
source tools/progress.sh
APP="${OUT:+$OUT/}Code Cat.app"
A="$APP/Contents"
rm -rf "$APP" && mkdir -p "$A/MacOS" "$A/Resources"
step "Compiling Code Cat"
# Compiled from a copy, so saving a file mid-build is harmless.
SRC=$(mktemp -d); trap 'rm -rf "$SRC"' EXIT; cp Sources/*.swift "$SRC/"
run nice -n 19 swiftc -O -swift-version 5 -target $(uname -m)-apple-macos26.0 "$SRC"/*.swift -o "$A/MacOS/CodeCat"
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
<key>NSAppleEventsUsageDescription</key><string>Code Cat asks your music app to shuffle only when you press Demo next to Bob along when music plays. With Browse along with you on, it asks your browser only for the address of the page in front, so your pet can browse the same site on its phone.</string>
</dict></plist>
P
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
# macOS ties permissions (Accessibility, Screen Recording, microphone) to the signing certificate.
# Signing every build with the same certificate keeps them; ad-hoc signing is new each build and loses them.
# The certificate is "Code Cat Signing" (self-signed, made in Keychain Access). Set CODECAT_SIGN_ID to use
# another, or to "-" for ad-hoc. Without it (another Mac, GitHub's build) she falls back to ad-hoc.
step "Signing"
WANT=${CODECAT_SIGN_ID:-${SIGN:-Code Cat Signing}}
# Signed by fingerprint, so two certificates with the same name can't make codesign refuse.
ID=""; [[ "$WANT" == - ]] && ID=-
[[ -z "$ID" ]] && ID=$(security find-identity -p codesigning 2>/dev/null | awk -v n="\"$WANT\"" -v h=" $WANT " 'index($0, n) || index($0, h) {print $2; exit}')
if [[ -z "$ID" ]]; then
  # An Apple Development certificate carries its owner's name, so the DMG never uses one.
  [[ -z "$CODECAT_NO_DEV_CERT" ]] && ID=$(security find-identity -v -p codesigning | awk '/Apple Development/{print $2; exit}')
  HOW="ad hoc"; [[ -n "$ID" ]] && HOW="with your Apple Development certificate"
  say "WARNING: no \"$WANT\" certificate in your keychain, so this build is signed $HOW"
  say "         and macOS may ask for Code Cat's permissions again. To sign it, double-click your"
  say "         Code Cat Signing .p12 (from your password manager) to add it to Keychain, then build again."
  ID=${ID:--}
fi
run codesign --force --sign "$ID" "$APP"
[[ -n "$CC_NESTED" ]] && exit 0
finish "Built $APP"
[[ "$1" == check ]] && { mkdir -p "$2"; "$A/MacOS/CodeCat" --check "${2:a}" ${3:+"${3:a}"}; }
exit 0

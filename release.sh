#!/bin/zsh
# ./release.sh   build a signed Code Cat.dmg from main and publish it as a GitHub release, from this Mac.
#
# Asks for the version, title and notes right here in the terminal, shows a summary, and only
# publishes once you say yes. Always builds main as it is on GitHub, in a separate fresh copy, so
# whatever you have open in this folder (nightly, unsaved work) never ends up in a release, and
# you're still on your branch afterwards.
# Needs: gh (signed in: gh auth login), your Developer ID Application certificate in your keychain,
# and the code-cat-notary profile for Apple's notary service. SIGNING.md sets both up.
set -e
cd "$(dirname "$0")"
REPO=CGnomazoid/code-cat
REF=origin/main

# --- looks -----------------------------------------------------------------------------------
if [[ -t 1 ]]; then
  B=$'\e[1m' D=$'\e[2m' R=$'\e[0m' OR=$'\e[38;5;209m' GR=$'\e[32m' YE=$'\e[33m' RE=$'\e[31m'
else
  B= D= R= OR= GR= YE= RE=
fi
say()  { print -r -- "$*" }
ok()   { print -r -- "  ${GR}✓${R} $*" }
warn() { print -r -- "  ${YE}!${R} $*" }
die()  { print -r -- "  ${RE}✗${R} $*" >&2; exit 1 }
section() { print; print -r -- "${OR}${B}$*${R}" }
ask_yes() {  # ask_yes "Question" y|n   (the default)
  local a hint; [[ $2 == y ]] && hint="Y/n" || hint="y/N"
  read -r "a?  $1 ${D}[$hint]${R} " || a=""
  [[ -z $a ]] && a=$2
  [[ $a == [yY]* ]]
}

T=$(mktemp -d)
cleanup() {
  [[ -d "$T/src" ]] && git worktree remove --force "$T/src" 2>/dev/null
  rm -rf "$T"
}
trap cleanup EXIT INT TERM

print
print -r -- "${OR}   /\\_/\\ ${R}"
print -r -- "${OR}  ( o.o )${R}  ${B}Code Cat release${R}"
print -r -- "${OR}   > ^ < ${R}  ${D}builds, signs and publishes from this Mac${R}"

# --- checks ----------------------------------------------------------------------------------
section "Checking"
command -v gh >/dev/null || die "gh isn't installed. Install it with: brew install gh"
gh auth status -h github.com >/dev/null 2>&1 || die "gh isn't signed in. Run: gh auth login"
ok "GitHub CLI signed in"
git fetch -q --tags --force origin main || die "Couldn't fetch from GitHub."
SHA=$(git rev-parse --verify -q "$REF^{commit}") || die "Can't find $REF."
ok "Building ${B}main${R} as it is on GitHub: $(git log -1 --format='%h %s' "$SHA" | cut -c1-70)"
if git rev-parse -q --verify main >/dev/null && [[ -n "$(git rev-list origin/main..main 2>/dev/null)" ]]; then
  warn "Your local main has commits that aren't on GitHub. They won't be in this release; push main first if they should be."
  ask_yes "Go on without them?" n || exit 1
fi
SIGNED=1
if security find-identity -v -p codesigning 2>/dev/null | grep -qF '"Developer ID Application: '; then
  ok "Developer ID Application certificate is in your keychain"
  source tools/notarize.sh
  notary_ready || die "There's no way to sign in to Apple's notary service. Save it once with:
      xcrun notarytool store-credentials $NOTARY_PROFILE --key /path/to/AuthKey_XXXX.p8 --key-id XXXX --issuer XXXX
    (SIGNING.md has the details.)"
  ok "Can sign in to Apple's notary service"
else
  SIGNED=""
  warn "There's no valid Developer ID Application certificate in your keychain."
  say  "    Double-click your Developer ID .p12 (from your password manager) to add it, then run this again."
  say  "    Without it the release isn't notarized: Macs block it the first time, and updates lose permissions."
  ask_yes "Release it unsigned anyway?" n || exit 1
fi

autoload -Uz is-at-least
LATEST=$(gh release view -R $REPO --json tagName -q .tagName 2>/dev/null || true)
TOP=$(git tag --list 'v[0-9]*' --sort=-v:refname | head -n 1)
IFS=. read -r MA MI PA <<< "${TOP#v}"
NEXT="${MA:-1}.${MI:-0}.$(( ${PA:-0} + 1 ))"
say "  ${D}Latest release: ${LATEST:-none}   Highest tag: ${TOP:-none}${R}"

# --- a DMG you already built ------------------------------------------------------------------
# ./release.sh --skip-build (or yes to the question) publishes ./Code Cat.dmg instead of building.
# It has to be a release build of main as it is on GitHub, signed, with the version being released.
USE_DMG=""
if [[ $1 == --skip-build ]]; then
  [[ -f "Code Cat.dmg" ]] || die "There's no Code Cat.dmg in this folder to use."
  USE_DMG=1
elif [[ -f "Code Cat.dmg" ]]; then
  say "  ${D}Found Code Cat.dmg from $(stat -f '%Sm' -t '%b %e %l:%M %p' "Code Cat.dmg" 2>/dev/null)${R}"
  ask_yes "Use the DMG you already built?" n && USE_DMG=1
fi
if [[ -n $USE_DMG ]]; then
  section "Checking your DMG"
  mkdir -p "$T/out" "$T/peek"; cp "Code Cat.dmg" "$T/out/Code.Cat.dmg"
  hdiutil attach -quiet -readonly -nobrowse -mountpoint "$T/peek" "$T/out/Code.Cat.dmg" || die "Couldn't open Code Cat.dmg."
  P="$T/peek/Code Cat.app/Contents/Info.plist"
  DMG_VERSION=$(plutil -extract CFBundleShortVersionString raw "$P" 2>/dev/null || true)
  DMG_BRANCH=$(plutil -extract CodeCatBranch raw "$P" 2>/dev/null || true)
  DMG_COMMIT=$(plutil -extract CodeCatCommit raw "$P" 2>/dev/null || true)
  DMG_SIGNER=$(codesign -dv --verbose=2 "$T/peek/Code Cat.app" 2>&1 | sed -n 's/^Authority=//p' | head -n 1)
  DMG_STAPLED=""; xcrun stapler validate -q "$T/out/Code.Cat.dmg" >/dev/null 2>&1 && DMG_STAPLED=1
  hdiutil detach -quiet "$T/peek"
  say "  Version   ${DMG_VERSION:-unknown}"
  if [[ -n $DMG_BRANCH ]]; then say "  Built from ${DMG_BRANCH}"
  elif [[ -n $DMG_COMMIT ]]; then say "  Built from commit ${DMG_COMMIT:0:7}"
  else say "  Built from ${D}not recorded${R}"; fi
  say "  Signed by ${DMG_SIGNER:-nobody (ad hoc)}"
  [[ -n $DMG_STAPLED ]] && say "  Notarized yes, ticket stapled" || say "  Notarized ${YE}no${R}"
  [[ -n $DMG_BRANCH ]] && die "That's a development build of ${DMG_BRANCH%% *}, not a release. Run without --skip-build and I'll build main."
  [[ $DMG_VERSION =~ '^[0-9]+\.[0-9]+\.[0-9]+$' ]] || die "Can't read the DMG's version."
  [[ -n $SIGNED && $DMG_SIGNER != "Developer ID Application: "* ]] && die "It isn't signed with Developer ID. Run without --skip-build and I'll build a signed one."
  [[ -n $SIGNED && -z $DMG_STAPLED ]] && die "It isn't notarized. Run without --skip-build and I'll build and notarize it."
  if [[ -n $DMG_COMMIT ]]; then
    [[ $DMG_COMMIT == *-dirty ]] && die "It was built with changes that weren't committed. Run without --skip-build and I'll build main."
    [[ $DMG_COMMIT == "$SHA" ]] || die "It was built from ${DMG_COMMIT:0:7}, but main on GitHub is ${SHA:0:7}. Run without --skip-build and I'll build main."
    ok "Built from main as it is on GitHub"
  else
    warn "This DMG doesn't say which commit it came from, so I can't confirm it's main ${SHA:0:7}."
    ask_yes "Use it anyway?" n || exit 1
  fi
  if [[ -n $TOP ]] && ! is-at-least "${TOP#v}" "$DMG_VERSION"; then
    die "It's version $DMG_VERSION, lower than ${TOP#v}. Build it with VERSION=$NEXT ./make-dmg.sh, or run without --skip-build."
  fi
  ok "Releasing it as v$DMG_VERSION, the version inside it"
fi

# --- questions -------------------------------------------------------------------------------
section "About this release"
VERSION=$NEXT
[[ -n $USE_DMG ]] && VERSION=$DMG_VERSION
while [[ -z $USE_DMG ]]; do
  vared -p "  Version: " VERSION
  VERSION=${VERSION#v}
  [[ $VERSION =~ '^[0-9]+\.[0-9]+\.[0-9]+$' ]] && break
  warn "Use three numbers, like $NEXT."
done
if [[ -z $USE_DMG && -n $TOP ]] && ! is-at-least "${TOP#v}" "$VERSION"; then
  warn "$VERSION is lower than ${TOP#v}. The app only updates to a higher number, so nobody would get it."
  ask_yes "Use $VERSION anyway?" n || exit 1
fi

TITLE="Code Cat $VERSION"
vared -p "  Title: " TITLE

say "  Notes ${D}(type them, then press Return on an empty line; leave empty for an automatic list of changes)${R}"
NOTES=()
while IFS= read -r "line?  ${D}│${R} "; do
  [[ -z $line ]] && break
  NOTES+=("$line")
done

# One line she says once, the first time people open this version after updating.
# It lives in Resources/whats-new.txt on main, so a change is committed there before the build.
# If there's a line from last time you can keep it (good for a quick patch), and then
# Resources/whats-new-since.txt records which version first said it, so people who already heard
# it there don't hear it again. Otherwise it starts empty; left empty, she just says she's updated.
CUR=$(git show "${SHA}:Resources/whats-new.txt" 2>/dev/null || true)
CUR_SINCE=$(git show "${SHA}:Resources/whats-new-since.txt" 2>/dev/null || true)
CUR_SINCE=${CUR_SINCE//[[:space:]]/}
SAYS="" SINCE="" KEPT=""
if [[ -n $USE_DMG ]]; then
  SAYS=$CUR SINCE=$CUR_SINCE
  say "  ${D}Astra says what's already in your DMG's build of main.${R}"
else
  if [[ -n $CUR ]]; then
    # Which release first said it: the file says, or else the first release tag after the commit that wrote it.
    FIRST=$CUR_SINCE
    if [[ -z $FIRST ]]; then
      c=$(git log -1 --format=%H "$SHA" -- Resources/whats-new.txt)
      [[ -n $c ]] && FIRST=$(git tag --contains "$c" --list 'v[0-9]*' --sort=v:refname | head -n 1)
      FIRST=${FIRST#v}
    fi
    say "  Last time Astra said${FIRST:+ (since v$FIRST)}:"
    say "    ${B}\"$CUR\"${R}"
    if ask_yes "Keep the same line?" y; then
      SAYS=$CUR SINCE=$FIRST KEPT=1
      [[ -z $SINCE ]] && warn "Can't tell which release first said it, so people who already heard it will hear it again."
    fi
  fi
  if [[ -z $KEPT ]]; then
    say "  What should Astra say after people update? ${D}(one short line; leave empty and she just says she's updated)${R}"
    vared -p "  Astra says: " SAYS
    [[ -n $SAYS ]] && SINCE=$VERSION
  fi
fi
SAYS_NEW=""; [[ "$SAYS" != "$CUR" || "$SINCE" != "$CUR_SINCE" ]] && SAYS_NEW=1


{
  if (( ${#NOTES} )); then
    print -rl -- "${NOTES[@]}"
  else
    print "**What changed**"; print
    git log --no-merges --format='- %s' "${TOP:+$TOP..}$SHA"
  fi
  print
  print "**To install,** download **Code Cat.dmg** below, open it, and drag Code Cat onto Applications. You need a Mac with an Apple chip (M1 or later) and macOS 26 or later."
  print
  if [[ -n $SIGNED ]]; then
    print "Code Cat is signed and notarized by Apple, so it opens like any other app you download."
  else
    print "**The first time you open it, your Mac will block it.** Apple hasn't checked this build. The README shows [how to get past the warning](https://github.com/$REPO#install)."
  fi
} > "$T/notes.md"

EXISTS=""; gh release view "v$VERSION" -R $REPO >/dev/null 2>&1 && EXISTS=1

section "Summary"
say "  Version   ${B}v$VERSION${R}"
say "  Title     $TITLE"
if [[ -n $USE_DMG ]]; then
  say "  From      ${B}your Code Cat.dmg${R} (main @ ${DMG_COMMIT:0:7}${DMG_COMMIT:+ }${D}checked${R}, signed by ${DMG_SIGNER:-nobody})"
else
  say "  From      ${B}main${R} @ $(git rev-parse --short "$SHA") ${D}(not your current branch)${R}"
fi
[[ -n $SIGNED ]] && say "  Signed    ${GR}yes, Developer ID, notarized by Apple${R}" || say "  Signed    ${YE}no (ad hoc, not notarized)${R}"
[[ -n $SAYS ]] && say "  Astra     \"All done! I'm version $VERSION now. $SAYS\"" || say "  Astra     \"All done! I'm version $VERSION now.\""
[[ -n $SAYS && -n $SINCE && $SINCE != "$VERSION" ]] && say "            ${D}(same line as v$SINCE: people updating from v$SINCE or later just hear she's updated)${R}"
[[ -n $SAYS_NEW ]] && say "  ${YE}Commits that to main first (Resources/whats-new.txt).${R}"
[[ -n $EXISTS ]] && say "  ${YE}v$VERSION is already released: its Code Cat.dmg will be replaced.${R}"
say "  Then      removes every older release (their tags stay)"
say "  Notes:"
sed 's/^/    │ /' "$T/notes.md" | head -n 20
(( $(wc -l < "$T/notes.md") > 20 )) && say "    │ …"
print
ask_yes "Build and publish?" n || { say "  Nothing was published."; exit 0 }

# --- build -----------------------------------------------------------------------------------
if [[ -z $USE_DMG ]]; then
section "Building"
git worktree add -q --detach "$T/src" "$SHA"
if [[ -n $SAYS_NEW ]]; then
  if [[ -n $SAYS ]]; then print -r -- "$SAYS" > "$T/src/Resources/whats-new.txt"; else : > "$T/src/Resources/whats-new.txt"; fi
  if [[ -n $SINCE ]]; then print -r -- "$SINCE" > "$T/src/Resources/whats-new-since.txt"; else rm -f "$T/src/Resources/whats-new-since.txt"; fi
  # [skip ci]: this Mac makes the release, so GitHub shouldn't make another one for this commit.
  git -C "$T/src" add -A Resources
  if [[ -n $KEPT ]]; then MSG="Astra keeps her v$SINCE line for $VERSION [skip ci]"; else MSG="What Astra says after updating to $VERSION [skip ci]"; fi
  git -C "$T/src" commit -q -m "$MSG"
  SHA=$(git -C "$T/src" rev-parse HEAD)
fi
( cd "$T/src" && CODECAT_REQUIRE_NOTARIZE=$SIGNED VERSION=$VERSION BUILD=$(git rev-list --count HEAD) ./make-dmg.sh ) || die "The build failed (see above). Nothing was published."
mkdir "$T/out" && mv "$T/src/Code Cat.dmg" "$T/out/Code.Cat.dmg"
fi

section "Checking the disk image"
DISK="$T/disk"; mkdir "$DISK"
hdiutil attach -quiet -readonly -nobrowse -mountpoint "$DISK" "$T/out/Code.Cat.dmg"
APP="$DISK/Code Cat.app"
check() {
  codesign --verify --deep --strict "$APP" 2>/dev/null || { warn "The app's signature doesn't verify."; return 1 }
  ok "Signature verifies"
  local have=$(plutil -extract CFBundleShortVersionString raw "$APP/Contents/Info.plist")
  [[ $have == "$VERSION" ]] || { warn "The app says version $have, not $VERSION."; return 1 }
  ok "App version is $VERSION"
  plutil -extract CodeCatBranch raw "$APP/Contents/Info.plist" >/dev/null 2>&1 \
    && { warn "This is marked as a development build, not a release."; return 1 }
  ok "Release build, not a nightly"
  if [[ -n $SIGNED ]]; then
    codesign -dv --verbose=2 "$APP" 2>&1 | grep -q '^Authority=Developer ID Application: ' \
      || { warn "The app isn't signed with Developer ID."; return 1 }
    ok "Signed with Developer ID"
    codesign -dv "$APP" 2>&1 | grep -q 'flags=.*(runtime)' || { warn "The app doesn't have the hardened runtime."; return 1 }
    xcrun stapler validate -q "$APP" >/dev/null 2>&1 || { warn "The app has no notarization ticket stapled."; return 1 }
    xcrun stapler validate -q "$T/out/Code.Cat.dmg" >/dev/null 2>&1 || { warn "The disk image has no notarization ticket stapled."; return 1 }
    ok "Notarized, tickets stapled to the app and the disk image"
    spctl --assess --type exec "$APP" 2>/dev/null || { warn "Gatekeeper wouldn't open the app."; return 1 }
    spctl --assess --type open --context context:primary-signature "$T/out/Code.Cat.dmg" 2>/dev/null \
      || { warn "Gatekeeper wouldn't open the disk image."; return 1 }
    ok "Gatekeeper accepts both"
  fi
}
GOOD=1; check || GOOD=""
hdiutil detach -quiet "$DISK"
[[ -n $GOOD ]] || die "The disk image didn't pass, so nothing was published."

# --- publish ---------------------------------------------------------------------------------
section "Publishing"
if [[ -n $SAYS_NEW ]]; then
  # Braces matter: in zsh "$SHA:r..." would read :r as a modifier and eat it.
  if ! out=$(git -C "$T/src" push origin "${SHA}:refs/heads/main" 2>&1); then
    print -r -- "$out" | sed 's/^/    /'
    if [[ $out == *non-fast-forward* || $out == *"fetch first"* || $out == *rejected* ]]; then
      die "main changed on GitHub while this ran. Nothing was published; run this again."
    fi
    die "Couldn't add the new line to main (see above). Nothing was published."
  fi
  ok "Added what Astra says to main"
fi
if [[ -n $EXISTS ]]; then
  gh release upload "v$VERSION" "$T/out/Code.Cat.dmg#Code Cat.dmg" --clobber -R $REPO
  gh release edit "v$VERSION" --title "$TITLE" --notes-file "$T/notes.md" -R $REPO --prerelease=false --draft=false --latest >/dev/null
  ok "Replaced the Code Cat.dmg on v$VERSION"
else
  gh release create "v$VERSION" "$T/out/Code.Cat.dmg#Code Cat.dmg" -R $REPO --target "$SHA" \
    --title "$TITLE" --notes-file "$T/notes.md" --latest >/dev/null
  ok "Published v$VERSION"
fi
git fetch -q --tags --force origin

# Only once the new one is live, marked latest, with its DMG attached.
live=$(gh release view -R $REPO --json tagName,assets -q '.tagName + " " + ([.assets[].name] | join(","))' 2>/dev/null || true)
if [[ $live == "v$VERSION "*Code.Cat.dmg* ]]; then
  removed=0
  for tag in ${(f)"$(gh release list -R $REPO --limit 1000 --json tagName -q '.[].tagName')"}; do
    [[ -z $tag || $tag == "v$VERSION" ]] && continue
    gh release delete "$tag" --yes -R $REPO && (( ++removed ))
  done
  ok "Removed $removed older release$([[ $removed == 1 ]] || print s) (tags kept)"
else
  warn "Couldn't confirm v$VERSION is live with its DMG, so older releases were left alone."
fi

print
print -r -- "${OR}  =^.^=${R}  ${B}Done.${R} https://github.com/$REPO/releases/tag/v$VERSION"

#!/bin/zsh
# ./release.sh   build a signed Code Cat.dmg from main and publish it as a GitHub release, from this Mac.
#
# Asks for the version, title and notes right here in the terminal, shows a summary, and only
# publishes once you say yes. Builds from a fresh copy of origin/main, so whatever you have open
# in this folder (nightly, unsaved work) doesn't matter and isn't touched.
# Needs: gh (signed in: gh auth login) and the "Code Cat Signing" certificate in your keychain.
# CODECAT_RELEASE_REF=<branch or commit> builds something other than origin/main.
set -e
cd "$(dirname "$0")"
REPO=CGnomazoid/code-cat
REF=${CODECAT_RELEASE_REF:-origin/main}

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
ok "Building ${B}${REF#origin/}${R} at $(git log -1 --format='%h %s' "$SHA" | cut -c1-70)"
SIGNED=1
if security find-identity -p codesigning 2>/dev/null | grep -qF '"Code Cat Signing"'; then
  ok "Code Cat Signing certificate is in your keychain"
else
  SIGNED=""
  warn "The Code Cat Signing certificate isn't in your keychain."
  say  "    Double-click your Code Cat Signing .p12 (from your password manager) to add it, then run this again."
  say  "    Without it, people who update have to allow Code Cat's permissions again."
  ask_yes "Release it unsigned anyway?" n || exit 1
fi

LATEST=$(gh release view -R $REPO --json tagName -q .tagName 2>/dev/null || true)
TOP=$(git tag --list 'v[0-9]*' --sort=-v:refname | head -n 1)
IFS=. read -r MA MI PA <<< "${TOP#v}"
NEXT="${MA:-1}.${MI:-0}.$(( ${PA:-0} + 1 ))"
say "  ${D}Latest release: ${LATEST:-none}   Highest tag: ${TOP:-none}${R}"

# --- questions -------------------------------------------------------------------------------
section "About this release"
VERSION=$NEXT
while true; do
  vared -p "  Version: " VERSION
  VERSION=${VERSION#v}
  [[ $VERSION =~ '^[0-9]+\.[0-9]+\.[0-9]+$' ]] && break
  warn "Use three numbers, like $NEXT."
done
autoload -Uz is-at-least
if [[ -n $TOP ]] && ! is-at-least "${TOP#v}" "$VERSION"; then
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

PRE=""; ask_yes "Mark as a pre-release? (It won't be offered as an update.)" n && PRE=1
CLEAN=""; [[ -z $PRE ]] && ask_yes "Remove older releases afterwards? (Their tags stay.)" y && CLEAN=1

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
  print "**The first time you open it, your Mac will block it.** Apple hasn't checked this app. The README shows [how to get past the warning](https://github.com/$REPO#getting-past-the-security-warning)."
} > "$T/notes.md"

EXISTS=""; gh release view "v$VERSION" -R $REPO >/dev/null 2>&1 && EXISTS=1

section "Summary"
say "  Version   ${B}v$VERSION${R}${PRE:+  (pre-release)}"
say "  Title     $TITLE"
say "  From      ${REF#origin/} $(git rev-parse --short "$SHA")"
[[ -n $SIGNED ]] && say "  Signed    ${GR}yes, Code Cat Signing${R}" || say "  Signed    ${YE}no${R}"
[[ -n $EXISTS ]] && say "  ${YE}v$VERSION is already released: its Code Cat.dmg will be replaced.${R}"
[[ -n $CLEAN ]] && say "  Then      removes every other release, keeping tags"
say "  Notes:"
sed 's/^/    │ /' "$T/notes.md" | head -n 20
(( $(wc -l < "$T/notes.md") > 20 )) && say "    │ …"
print
ask_yes "Build and publish?" n || { say "  Nothing was published."; exit 0 }

# --- build -----------------------------------------------------------------------------------
section "Building"
git worktree add -q --detach "$T/src" "$SHA"
( cd "$T/src" && VERSION=$VERSION BUILD=$(git rev-list --count HEAD) ./make-dmg.sh ) || die "The build failed (see above). Nothing was published."
mkdir "$T/out" && mv "$T/src/Code Cat.dmg" "$T/out/Code.Cat.dmg"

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
  if [[ -n $SIGNED ]]; then
    codesign -dv --verbose=2 "$APP" 2>&1 | grep -qx 'Authority=Code Cat Signing' \
      || { warn "The app isn't signed with Code Cat Signing."; return 1 }
    ok "Signed with Code Cat Signing"
  fi
}
GOOD=1; check || GOOD=""
hdiutil detach -quiet "$DISK"
[[ -n $GOOD ]] || die "The disk image didn't pass, so nothing was published."

# --- publish ---------------------------------------------------------------------------------
section "Publishing"
if [[ -n $EXISTS ]]; then
  gh release upload "v$VERSION" "$T/out/Code.Cat.dmg#Code Cat.dmg" --clobber -R $REPO
  gh release edit "v$VERSION" --title "$TITLE" --notes-file "$T/notes.md" -R $REPO ${PRE:+--prerelease} >/dev/null
  ok "Replaced the Code Cat.dmg on v$VERSION"
else
  gh release create "v$VERSION" "$T/out/Code.Cat.dmg#Code Cat.dmg" -R $REPO --target "$SHA" \
    --title "$TITLE" --notes-file "$T/notes.md" ${PRE:+--prerelease} ${PRE:---latest} >/dev/null
  ok "Published v$VERSION"
fi
git fetch -q --tags --force origin

if [[ -n $CLEAN ]]; then
  gh release list -R $REPO --limit 1000 --json tagName -q '.[].tagName' | while read -r tag; do
    [[ -z $tag || $tag == "v$VERSION" ]] && continue
    gh release delete "$tag" --yes -R $REPO && ok "Removed release $tag (tag kept)"
  done
fi

print
print -r -- "${OR}  =^.^=${R}  ${B}Done.${R} https://github.com/$REPO/releases/tag/v$VERSION"

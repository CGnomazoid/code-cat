#!/bin/zsh
# ./release.sh   build a signed Code Cat.dmg from main and publish it as a GitHub release, from this Mac.
#
# Asks for the version, title and notes right here in the terminal, shows a summary, and only
# publishes once you say yes. Always builds main as it is on GitHub, in a separate fresh copy, so
# whatever you have open in this folder (nightly, unsaved work) never ends up in a release, and
# you're still on your branch afterwards.
# Needs: gh (signed in: gh auth login) and the "Code Cat Signing" certificate in your keychain.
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

# One line she says once, the first time people open this version after updating.
# It lives in Resources/whats-new.txt on main, so a change is committed there before the build.
# Starts empty every time; left empty, she just says she's on the new version.
CUR=$(git show "$SHA:Resources/whats-new.txt" 2>/dev/null || true)
SAYS=""
say "  What should Aster say after people update? ${D}(one short line; leave empty and she just says she's updated)${R}"
vared -p "  Aster says: " SAYS
SAYS_NEW=""; [[ "$SAYS" != "$CUR" ]] && SAYS_NEW=1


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
say "  Version   ${B}v$VERSION${R}"
say "  Title     $TITLE"
say "  From      ${B}main${R} @ $(git rev-parse --short "$SHA") ${D}(not your current branch)${R}"
[[ -n $SIGNED ]] && say "  Signed    ${GR}yes, Code Cat Signing${R}" || say "  Signed    ${YE}no${R}"
[[ -n $SAYS ]] && say "  Aster     \"All done! I'm version $VERSION now. $SAYS\"" || say "  Aster     \"All done! I'm version $VERSION now.\""
[[ -n $SAYS_NEW ]] && say "  ${YE}Commits that line to main first (Resources/whats-new.txt).${R}"
[[ -n $EXISTS ]] && say "  ${YE}v$VERSION is already released: its Code Cat.dmg will be replaced.${R}"
say "  Then      removes every older release (their tags stay)"
say "  Notes:"
sed 's/^/    │ /' "$T/notes.md" | head -n 20
(( $(wc -l < "$T/notes.md") > 20 )) && say "    │ …"
print
ask_yes "Build and publish?" n || { say "  Nothing was published."; exit 0 }

# --- build -----------------------------------------------------------------------------------
section "Building"
git worktree add -q --detach "$T/src" "$SHA"
if [[ -n $SAYS_NEW ]]; then
  if [[ -n $SAYS ]]; then print -r -- "$SAYS" > "$T/src/Resources/whats-new.txt"; else : > "$T/src/Resources/whats-new.txt"; fi
  # [skip ci]: this Mac makes the release, so GitHub shouldn't make another one for this commit.
  git -C "$T/src" add Resources/whats-new.txt
  git -C "$T/src" commit -q -m "What Aster says after updating to $VERSION [skip ci]"
  SHA=$(git -C "$T/src" rev-parse HEAD)
fi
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
  plutil -extract CodeCatBranch raw "$APP/Contents/Info.plist" >/dev/null 2>&1 \
    && { warn "This is marked as a development build, not a release."; return 1 }
  ok "Release build, not a nightly"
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
if [[ -n $SAYS_NEW ]]; then
  git -C "$T/src" push -q origin "$SHA:refs/heads/main" \
    || die "Couldn't add the new line to main (someone pushed to main since). Nothing was published; run this again."
  ok "Added what Aster says to main"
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

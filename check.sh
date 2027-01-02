#!/bin/zsh
# ./check.sh                 build, then check only what your changes touch (everything since origin/nightly)
# ./check.sh bar toys        check just these parts
# ./check.sh all             the lot, for before a release
# ./check.sh list            what there is
#   --in-front               show the windows while it runs (normally they stay behind the desktop picture)
# Pictures go to .build/checks/pictures, or to CHECK_DIR. Ends with an error if anything failed.
set -e
cd "$(dirname "$0")"

parts=(bar pet toys alerts calls chats sending menu space pets updates)  # the parts of --check, in Sources/Checks.swift
alone=(browse welcome files demos thoughts memory)                                     # bigger ones with a run of their own
everything=($parts welcome demos thoughts memory)                               # welcome includes files

typeset -aU want
front=()
for a in "$@"; do
  case $a in
    --in-front) front=(--in-front) ;;
    all) want+=($everything) ;;
    list)
      print -r -- "bar       her buttons, icons, the text box, switching assistants
pet       idling, petting, sleeping, looking around
toys      yarn and treats
alerts    agents that need you, notification banners
browse    her phone and a live homepage screenshot
calls     the phone, music, the beat
chats     talking to her
sending   what happens after a message is sent
menu      menu bar icon, hiding
space     moving out of the way, full screen
pets      pet files you put in .build/checks/pets
updates   finding and installing new versions
welcome   the sign-up guide and Settings windows (slow)
files     opening and sharing .codepet files
demos     the demos in Settings
thoughts  her thoughts, without asking the model
memory    what she remembers about you, without asking the model"
      exit 0 ;;
    *)
      (( ${parts[(Ie)$a]} || ${alone[(Ie)$a]} )) || { print -u2 -r -- "No check called \"$a\". See ./check.sh list"; exit 2; }
      want+=($a) ;;
  esac
done

if (( ! $#want )); then
  base=$(git merge-base HEAD origin/nightly 2>/dev/null || git rev-parse HEAD)
  for f in ${(f)"$(git diff --name-only $base; git ls-files --others --exclude-standard)"}; do
    case $f in
      Sources/(Bar|Brain|Brand|Screenshot|VoiceMode).swift|Resources/assistant-icons/*) want+=(bar) ;;
      Sources/(Pet|Sprites).swift|Resources/spritesheet.png) want+=(bar pet) ;;
      Sources/(Petting|Hand|Tiny|Carry).swift|Resources/(petting|moments|turns|hand-mask|carried|scruff-hand).png) want+=(pet) ;;
      Sources/Toys.swift) want+=(toys) ;;
      Sources/Life.swift) want+=(alerts pet) ;;
      Sources/BrowseAlong.swift|tools/blood-browser.sh) want+=(browse) ;;
      Sources/(Calls|Music|AppleMusic).swift|Resources/phone*) want+=(calls) ;;
      Sources/(PetChats|Bubble*|LocalModel).swift) want+=(chats) ;;
      Sources/(Memories|MemoryCheck).swift) want+=(memory chats) ;;
      Sources/MemorySettings.swift) want+=(welcome) ;;
      Sources/(DesktopApp|Dictation*|LocalSpeech|CharacterVoices).swift) want+=(bar sending) ;;
      Sources/MenuBar.swift|Resources/menubar.png) want+=(menu) ;;
      Sources/(Space|Naps|FullScreen).swift) want+=(space) ;;
      Sources/Updates.swift|Resources/whats-new.txt) want+=(updates) ;;
      Sources/(Welcome|WelcomeLook|Settings|Advanced|PetMaker).swift) want+=(welcome) ;;
      Sources/(PetFile|PetShelf).swift) want+=(files) ;;
      Sources/(Demos|BehaviorDemos).swift) want+=(demos) ;;
      Sources/(Thoughts|ThoughtLines|OwnThoughts).swift) want+=(thoughts) ;;
      Sources/(SelfCheck|Checks).swift) ;;  # the checks themselves: name the part you changed
      Sources/*|Resources/*) print -r -- "No check covers $f. Look at it in the app." ;;
    esac
  done
fi

# Building is most of the wait, so it's skipped when nothing has changed since the last one.
made="Code Cat.app/Contents/MacOS/CodeCat"
if [[ -x $made && -z $(find Sources Resources pets tools build.sh CodeCat.entitlements -newer $made -print -quit) ]]; then
  print "Already built."
else
  ./build.sh
fi
(( $#want )) || { print "Built. Nothing to check; name a part to run one (./check.sh list)."; exit 0; }

dir=${CHECK_DIR:-.build/checks/pictures}; mkdir -p "$dir"; dir=${dir:a}
app="Code Cat.app/Contents/MacOS/CodeCat"
log=$(mktemp); trap 'rm -f "$log"' EXIT
failed=0
go() {  # one after the other: they slow each other down
  local rc=0
  # Out of sight, a stuck check would sit there forever, so each gets five minutes.
  perl -e 'alarm shift; exec @ARGV' 300 "$app" "$@" $front 2>&1 | tee "$log" | grep -E '^(ok|FAIL)|FAILED|[Ff]atal' || true
  rc=$pipestatus[1]
  (( rc )) && { print -r -- "FAIL it stopped early ($rc)"; tail -n 5 "$log"; failed=1; }
  grep -qE '^FAIL' "$log" && failed=1
  grep -qE '^ok' "$log" || [[ "$*" == *"--only pets" ]] || { print "FAIL nothing was checked"; failed=1; }
  return 0
}

print -r -- "Checking: $want"
some=(${want:*parts})
(( $#some )) && go --check "$dir" --only "${(j:,:)some}"
for w in ${want:*alone}; do
  if [[ $w == thoughts ]]; then go --check-thoughts "$dir" 0; else go --check-$w "$dir"; fi
done
print -r -- "Pictures: $dir"
(( failed )) && { print "Something failed."; exit 1; }
print "All fine."

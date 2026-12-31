# Progress display for build.sh and make-dmg.sh. Sourced, not run.
#
#   step "Label"     starts the next step and redraws the bar
#   run cmd args...  runs a command with its output held back; shows it if there was any,
#                    and on failure names the step and prints everything the command said
#   say "text"       prints a line above the bar
#   finish "text"    fills the bar and ends with a last line
#
# In a terminal the bar redraws in place. Elsewhere (GitHub's logs, a pipe) each step is its own line.
# make-dmg.sh runs build.sh as part of its steps: it exports CC_STEPS and CC_STEP, and CC_NESTED
# so build.sh leaves the bar open.

: ${CC_STEPS:=1} ${CC_STEP:=0}
CC_LABEL=""
[[ -t 1 ]] && CC_TTY=1 || CC_TTY=""

_cc_draw() {
  if [[ -n $CC_TTY ]]; then
    # cli-kit's hearts bar (https://github.com/benjilx/cli-kit), in zsh.
    local filled=$(( CC_STEP * 12 / CC_STEPS )) bar=""
    (( filled > 12 )) && filled=12
    repeat $filled bar+="♥ "
    repeat $(( 12 - filled )) bar+="♡ "
    printf '\r\033[K%s[%d/%d] %s' "$bar" "$CC_STEP" "$CC_STEPS" "$CC_LABEL"
  else
    printf '[%d/%d] %s\n' "$CC_STEP" "$CC_STEPS" "$CC_LABEL"
  fi
}

_cc_clear() { [[ -n $CC_TTY ]] && printf '\r\033[K'; return 0 }

step() { CC_STEP=$(( CC_STEP + 1 )); CC_LABEL=$1; _cc_draw }

say() { _cc_clear; print -r -- "$*"; [[ -n $CC_TTY && -n $CC_LABEL ]] && _cc_draw; return 0 }

run() {
  local out rc=0
  out=$("$@" 2>&1) || rc=$?
  if (( rc )); then
    _cc_clear
    print -u2 -r -- "✗ Failed at step $CC_STEP of $CC_STEPS: $CC_LABEL"
    [[ -n $out ]] && print -u2 -r -- "$out"
    exit $rc
  fi
  [[ -n $out ]] && say "$out"
  return 0
}

finish() {
  CC_STEP=$CC_STEPS; CC_LABEL="Done"
  [[ -n $CC_TTY ]] && { _cc_draw; printf '\n' }
  print -r -- "$*"
}

# Progress display for build.sh and make-dmg.sh. Sourced, not run.
#
#   step "Label"     starts the next step and redraws the cat
#   run cmd args...  runs a command with its output held back; shows it if there was any,
#                    and on failure names the step and prints everything the command said
#   say "text"       prints a line above the cat
#   finish "text"    stops the cat and ends with a last line
#
# In a terminal the cat redraws in place. Elsewhere (GitHub's logs, a pipe) each step is its own line.
# make-dmg.sh runs build.sh as part of its steps: it exports CC_STEPS and CC_STEP, and CC_NESTED
# so build.sh leaves the progress line open.

: ${CC_STEPS:=1} ${CC_STEP:=0}
CC_LABEL=""
[[ -t 1 && $TERM != dumb ]] && CC_TTY=1 || CC_TTY=""

_cc_draw() {
  if [[ -n $CC_TTY ]]; then
    local track=${1:-'~(=^.^=)             ><> '} color='' reset=''
    if [[ -z $NO_COLOR ]]; then
      color=$'\e[38;5;209m'
      reset=$'\e[0m'
    fi
    local line="[$CC_STEP/$CC_STEPS] $CC_LABEL"
    # Keep redraws on one row, even in a narrow split pane.
    local width=$(( ${COLUMNS:-80} - 1 ))
    (( width > 0 )) || return 0
    (( width >= 25 + ${#line} )) || track=''
    printf '\r\033[K%s%s%s%s' "$color" "$track" "$reset" "${line[1,width]}"
  else
    printf '[%d/%d] %s\n' "$CC_STEP" "$CC_STEPS" "$CC_LABEL"
  fi
}

_cc_clear() { [[ -n $CC_TTY ]] && printf '\r\033[K'; return 0 }

step() { CC_STEP=$(( CC_STEP + 1 )); CC_LABEL=$1; _cc_draw }

say() { _cc_clear; print -r -- "$*"; [[ -n $CC_TTY && -n $CC_LABEL ]] && _cc_draw; return 0 }

# Chase a fish while the foreground command works. zselect sleeps in the
# shell, so there is no subprocess to launch or clean up for each frame.
_cc_chase() {
  local -a poses=('~ᕕ(=^.^=)ᕗ' '∿╱(=^.^=)╲' '⌁ᕗ(=^.^=)ᕕ' '∼╲(=^.^=)╱')
  local -i frame=0 x
  local spaces='           '
  while true; do
    zselect -t 11 || :
    kill -0 $$ 2>/dev/null || break
    x=$(( frame % 12 ))
    _cc_draw "${spaces[1,x]}${poses[frame%4+1]}${spaces[1,11-x]}><> "
    (( ++frame ))
  done
}

# Store stdout in the caller's local out. Keep stdin (including heredocs)
# and the command's exit status intact. Only the animation runs in back.
_cc_capture() {
  local animator='' rc=0
  if [[ -n $CC_TTY ]] && zmodload zsh/zselect 2>/dev/null; then
    _cc_chase &
    animator=$!
  fi
  {
    out=$("$@") || rc=$?
  } always {
    if [[ -n $animator ]]; then
      kill "$animator" 2>/dev/null || :
      wait "$animator" 2>/dev/null || :
    fi
  }
  return $rc
}

_cc_combined() { "$@" 2>&1 }

run() {
  local out rc=0
  _cc_capture _cc_combined "$@" || rc=$?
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
  [[ -n $CC_TTY ]] && { _cc_draw '           ~(=^ω^=)  ♥   '; printf '\n' }
  print -r -- "$*"
}

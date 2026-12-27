#!/bin/sh
# Codex hook for Code Cat, a Mac desktop pet.
# Passes her what happened, the session's id and the app it runs in, never what was said.
# Does nothing if she isn't running.
pgrep -xq CodeCat || exit 0
in=$(cat)
field() { printf %s "$in" | grep -o "\"$1\" *: *\"[A-Za-z0-9_-]*\"" | head -n 1 | sed 's/.*"\([^"]*\)"$/\1/'; }
case $(field hook_event_name) in
    Stop) what=done ;;
    PermissionRequest) what=needs ;;
    UserPromptSubmit) what=prompt ;;
    *) exit 0 ;;
esac
# The app the terminal belongs to (Terminal, iTerm, an editor), so a click can bring it forward.
app=$(printf %s "$__CFBundleIdentifier" | tr -cd 'A-Za-z0-9.-')
open -g "code-cat://$what?id=$(field session_id)&from=codex&app=$app"
exit 0

#!/bin/sh
# Passes Code Cat an event name and the session's ids, never what was said.
# Does nothing if it isn't running.
pgrep -xq CodeCat || exit 0
id=$(grep -o '"session_id" *: *"[A-Za-z0-9_-]*"' | head -n 1 | sed 's/.*"\([^"]*\)"$/\1/')
from=$(printf %s "$CLAUDE_CODE_ENTRYPOINT" | tr -cd 'a-z0-9-')
# The Claude app's own id for this session, so a click can open it.
tab=$(printf %s "$CLAUDE_CODE_HOST_SESSION_ID" | tr -cd 'A-Za-z0-9_-')
# The app a terminal session runs in (Terminal, iTerm, an editor), so a click can bring it forward.
app=$(printf %s "$__CFBundleIdentifier" | tr -cd 'A-Za-z0-9.-')
exec open -g "code-cat://$1?id=$id&from=$from&tab=$tab&app=$app"

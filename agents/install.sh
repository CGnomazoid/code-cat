#!/bin/sh
# Sets up Code Cat, a Mac desktop pet, for a coding agent:
#   curl -fsSL https://raw.githubusercontent.com/CGnomazoid/code-cat/main/agents/install.sh | sh -s codex
# Agents: codex, opencode, pi, hermes. (Claude Code has its own plugin.)
# It only adds Code Cat's own files and lines, and running it again won't add them twice.
set -e
base="https://raw.githubusercontent.com/CGnomazoid/code-cat/${CODE_CAT_REF:-main}/agents"
get() { mkdir -p "$(dirname "$2")"; curl -fsSL "$base/$1" -o "$2"; echo "Saved $2"; }

case "$1" in
codex)
    dir="${CODEX_HOME:-$HOME/.codex}"
    get codex/tell-cat.sh "$dir/code-cat/tell-cat.sh"
    chmod +x "$dir/code-cat/tell-cat.sh"
    config="$dir/config.toml"
    if grep -q "code-cat/tell-cat.sh" "$config" 2>/dev/null; then
        echo "Codex already has Code Cat's hooks in $config"
    else
        {
            printf '\n# Code Cat: tells the desktop pet when a session finishes or needs you\n'
            for event in Stop PermissionRequest UserPromptSubmit; do
                printf '[[hooks.%s]]\n[[hooks.%s.hooks]]\ntype = "command"\ncommand = "'"'"'%s'"'"'"\ntimeout = 5\n\n' \
                    "$event" "$event" "$dir/code-cat/tell-cat.sh"
            done
        } >> "$config"
        echo "Added Code Cat's hooks to $config"
    fi
    echo "Last step: open Codex, type /hooks and trust Code Cat's three hooks."
    ;;
opencode)
    get opencode/code-cat.js "${XDG_CONFIG_HOME:-$HOME/.config}/opencode/plugins/code-cat.js"
    echo "Done. New OpenCode sessions pick it up."
    ;;
pi)
    get pi/code-cat.ts "$HOME/.pi/agent/extensions/code-cat.ts"
    echo "Done. Start Pi again, or type /reload in a running one."
    ;;
hermes)
    dir="${HERMES_HOME:-$HOME/.hermes}/plugins/code-cat"
    get hermes/plugin.yaml "$dir/plugin.yaml"
    get hermes/__init__.py "$dir/__init__.py"
    if command -v hermes >/dev/null 2>&1; then
        hermes plugins enable code-cat
    else
        echo "Last step: run  hermes plugins enable code-cat"
    fi
    ;;
*)
    echo "Which agent? codex, opencode, pi or hermes" >&2
    exit 1
    ;;
esac

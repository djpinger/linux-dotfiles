#!/usr/bin/env bash
# Claude Code hook (Stop, SessionStart): copy the session's /rename name to its herdr
# agent name, which herdr-world shows on Town desks and Board cards. herdr agent names
# must be lowercase [a-z0-9_-], start with a letter, and fit in 32 characters.
# Sessions never renamed are left alone, so names set by hand in herdr stay.
set -uo pipefail

pane=${HERDR_PANE_ID:-}
[ -n "$pane" ] && command -v herdr >/dev/null && command -v jq >/dev/null || exit 0

transcript=$(jq -r '.transcript_path // empty')
[ -f "$transcript" ] || exit 0

title=$(grep -o '"customTitle":"[^"]*"' "$transcript" | tail -1 | sed 's/^"customTitle":"//; s/"$//')
[ -n "$title" ] || exit 0

name=$(printf '%s' "$title" | tr '[:upper:]' '[:lower:]' | sed -E 's/[^a-z0-9_-]+/-/g; s/-+/-/g; s/^[^a-z]+//; s/-+$//' | cut -c1-32)
name=${name%-}
[ -n "$name" ] || exit 0

current=$(herdr agent get "$pane" 2>/dev/null | jq -r '.result.agent.name // empty')
[ "$current" = "$name" ] || herdr agent rename "$pane" "$name" >/dev/null

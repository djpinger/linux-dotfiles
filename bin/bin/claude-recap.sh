#!/usr/bin/env bash
# Requires jq. Print what happened in Claude Code sessions since a cutoff, for the /recap skill to summarize.
# Usage: claude-recap.sh [YYYY-MM-DD | Nh]   (default: since yesterday 00:00 local)
# Sessions open in herdr come first; closed sessions with prompts in the window follow.
set -uo pipefail

arg=${1:-}
if [[ $arg =~ ^([0-9]+)h$ ]]; then
  cutoff=$(( $(date +%s) - ${BASH_REMATCH[1]} * 3600 ))
else
  day=${arg:-$(date -v-1d +%Y-%m-%d 2>/dev/null || date -d yesterday +%Y-%m-%d)}
  cutoff=$(date -j -f '%Y-%m-%d %H:%M:%S' "$day 00:00:00" +%s 2>/dev/null || date -d "$day 00:00:00" +%s)
fi
since_human=$(date -r "$cutoff" '+%Y-%m-%d %H:%M' 2>/dev/null || date -d "@$cutoff" '+%Y-%m-%d %H:%M')
echo "# Claude sessions since $since_human"

stamp=$(mktemp); meta=$(mktemp); trap 'rm -f "$stamp" "$meta"' EXIT

# "session id<TAB>workspace<TAB>pane title" for every agent pane in the running herdr server (if any)
if command -v herdr >/dev/null && snap=$(herdr api snapshot 2>/dev/null); then
  jq -r '.result.snapshot as $s
    | ($s.workspaces | map({(.workspace_id): .label}) | add) as $ws
    | $s.panes[] | select(.agent_session.value?)
    | [.agent_session.value, ($ws[.workspace_id] // .workspace_id), (.terminal_title_stripped // "")] | @tsv' <<<"$snap" >"$meta"
fi
touch -t "$(date -r "$cutoff" +%Y%m%d%H%M 2>/dev/null || date -d "@$cutoff" +%Y%m%d%H%M)" "$stamp"

digest() {
  jq -R -r --argjson c "$cutoff" '
    fromjson? | select(.timestamp? and (.isSidechain | not) and (.isMeta | not) and (.isCompactSummary | not))
    | select((.timestamp[:19] + "Z" | fromdateiso8601) >= $c)
    | (.timestamp[:16] | sub("T"; " ")) as $t
    | if .type == "user" then
        (if (.message.content | type) == "string" then .message.content
         else [.message.content[]? | select(.type == "text") | .text] | join(" ") end) as $u
        | select($u != "" and ($u | test("^\\s*<(system-reminder|command-|local-command|task-notification)") | not))
        | "\($t) UTC  USER: \($u | gsub("\\s+"; " ") | .[:600])"
      elif .type == "assistant" then
        ([.message.content[]? | select(.type == "text") | .text] | join(" ")) as $a
        | select($a != "") | "\($t) UTC  CLAUDE: \($a | gsub("\\s+"; " "))"
      else empty end' "$1"
}

print_session() {
  local f=$1 status=$2 id body cwd
  id=$(basename "$f" .jsonl)
  body=$(digest "$f")
  grep -q ' USER: ' <<<"$body" || return 0
  cwd=$(grep -m1 -o '"cwd":"[^"]*"' "$f" | cut -d'"' -f4)
  IFS=$'\t' read -r _ ws title < <(grep -m1 "^$id"$'\t' "$meta" || true)
  printf '\n## %s  [%s]  %s\n' "${ws:-(no workspace)}" "$status" "${cwd:-?}"
  printf 'session: %s%s\n' "$id" "${title:+  |  pane title: $title}"
  # Earlier replies trimmed; the final reply kept long because it is where the session left off.
  awk '/ CLAUDE: /{ if (last) print substr(last, 1, 400); last=$0; next } { if (last) { print substr(last, 1, 400); last="" } print }
       END { if (last) print "LAST REPLY: " substr(last, 1, 3000) }' <<<"$body"
}

files=$(find "$HOME/.claude/projects" -maxdepth 2 -name '*.jsonl' -newer "$stamp" 2>/dev/null || true)
is_open() { grep -q "^$(basename "$1" .jsonl)"$'\t' "$meta"; }
for f in $files; do if is_open "$f"; then print_session "$f" open; fi; done
for f in $files; do if ! is_open "$f"; then print_session "$f" closed; fi; done
exit 0

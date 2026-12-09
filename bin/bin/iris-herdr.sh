#!/usr/bin/env bash
# Show iris agents as herdr agents: an "iris" workspace with one tab per ticket, each
# running iris-herdr-view, which reports the ticket's state (working / blocked / idle)
# so the herdr sidebar and herdr-world see it like any other agent.
#
# Usage:
#   iris-herdr.sh up [--done-since 24h]    create the iris workspace and start the sync in it
#   iris-herdr.sh sync [--done-since 24h]  keep one tab per ticket (what `up` runs)
# --done-since also shows tickets that finished within that window.
# Requires jq, herdr, and $IRISCTL set to the irisctl binary (e.g. in ~/.work).
set -uo pipefail

IRISCTL="${IRISCTL:-}"
HERDR="${HERDR_BIN_PATH:-herdr}"
DIR="$(cd "$(dirname "$0")" && pwd)"
VIEW="$DIR/iris-herdr-view"
WS_LABEL="iris"
SYNC_EVERY=15
TICKET_RE='^[A-Z][A-Z0-9]*-[0-9]+$'

die() { echo "iris-herdr: $*" >&2; exit 1; }
[ -n "$IRISCTL" ] || die "set IRISCTL to the irisctl binary"
[ -x "$IRISCTL" ] || die "irisctl not found at $IRISCTL (set IRISCTL)"
[ -x "$VIEW" ] || die "missing $VIEW"
command -v jq >/dev/null || die "jq is required"

snapshot() { "$HERDR" api snapshot 2>/dev/null | jq '.result.snapshot'; }
ws_id() { snapshot | jq -r --arg l "$WS_LABEL" '[.workspaces[] | select(.label == $l)][0].workspace_id // empty'; }

sync_once() {
  local done_since=$1 status snap ws want have t r pane tab
  status=$("$IRISCTL" status --json --done-since "$done_since" 2>/dev/null) \
    || { echo "$(date +%T) irisctl status failed (is the iris server up?)"; return; }
  ws=$(ws_id); [ -n "$ws" ] || { echo "$(date +%T) no '$WS_LABEL' workspace"; return; }
  snap=$(snapshot)
  want=$(jq -r '.[] | select((.status != "done" and .status != "cancelled") or env.SHOW_DONE == "1") | .ticket' <<<"$status")
  have=$(jq -r --arg w "$ws" '.tabs[] | select(.workspace_id == $w) | .label' <<<"$snap")

  for t in $want; do
    if grep -qx "$t" <<<"$have"; then
      # herdr restores tabs after a restart but not their commands: a ticket tab whose
      # pane no longer reports agent "iris" is a bare shell, so start the view again.
      pane=$(jq -r --arg w "$ws" --arg l "$t" '
        [.tabs[] | select(.workspace_id == $w and .label == $l)][0].tab_id as $tab
        | [.panes[] | select(.tab_id == $tab)][0] | select(.agent != "iris") | .pane_id // empty' <<<"$snap")
      [ -n "$pane" ] || continue
      "$HERDR" pane run "$pane" "exec '$VIEW' $t" >/dev/null 2>&1
      echo "$(date +%T) ~ $t restarted ($pane)"
      continue
    fi
    r=$("$HERDR" tab create --workspace "$ws" --label "$t" --cwd "$HOME" --no-focus 2>/dev/null)
    pane=$(jq -r '.result.root_pane.pane_id // empty' <<<"$r")
    [ -n "$pane" ] || { echo "$(date +%T) could not open a tab for $t: $r"; continue; }
    "$HERDR" pane run "$pane" "exec '$VIEW' $t" >/dev/null 2>&1
    echo "$(date +%T) + $t ($pane)"
  done

  # Close only ticket tabs whose ticket is gone; anything else in the workspace is yours.
  for t in $have; do
    [[ $t =~ $TICKET_RE ]] || continue
    grep -qx "$t" <<<"$want" && continue
    tab=$(jq -r --arg w "$ws" --arg l "$t" '[.tabs[] | select(.workspace_id == $w and .label == $l)][0].tab_id' <<<"$snap")
    "$HERDR" tab close "$tab" >/dev/null 2>&1 && echo "$(date +%T) - $t"
  done
}

cmd_sync() {
  local done_since=24h
  if [ "${1:-}" = "--done-since" ]; then done_since=${2:?--done-since needs a window, e.g. 24h}; export SHOW_DONE=1; fi
  echo "iris-herdr sync: every ${SYNC_EVERY}s${SHOW_DONE:+, including tickets done within $done_since}. Ctrl-C stops it."
  while :; do sync_once "$done_since"; sleep "$SYNC_EVERY"; done
}

cmd_up() {
  local ws snap tab pane
  ws=$(ws_id)
  if [ -z "$ws" ]; then
    ws=$("$HERDR" workspace create --label "$WS_LABEL" --cwd "$HOME" --no-focus 2>/dev/null \
      | jq -r '.result.workspace.workspace_id // .result.workspace_id // empty')
    [ -n "$ws" ] || die "could not create the '$WS_LABEL' workspace"
  fi
  snap=$(snapshot)
  # Reuse the "sync" tab, or a fresh workspace's only unnamed tab; never a ticket tab.
  tab=$(jq -r --arg w "$ws" --arg re "$TICKET_RE" '[.tabs[] | select(.workspace_id == $w)]
    | (map(select(.label == "sync"))[0] // (if length == 1 and (.[0].label | test($re) | not) then .[0] else null end))
    | .tab_id // empty' <<<"$snap")
  if [ -n "$tab" ]; then
    pane=$(jq -r --arg t "$tab" '[.panes[] | select(.tab_id == $t)][0].pane_id' <<<"$snap")
    "$HERDR" tab rename "$tab" sync >/dev/null 2>&1 || true
  else
    pane=$("$HERDR" tab create --workspace "$ws" --label sync --cwd "$HOME" --no-focus 2>/dev/null \
      | jq -r '.result.root_pane.pane_id // empty')
    [ -n "$pane" ] || die "could not open a sync tab"
  fi
  "$HERDR" pane run "$pane" "exec '$DIR/iris-herdr.sh' sync $*" >/dev/null
  echo "iris workspace $ws: sync running in $pane"
}

case "${1:-}" in
  up) shift; cmd_up "$@" ;;
  sync) shift; cmd_sync "$@" ;;
  *) sed -n '2,10p' "$0" | sed 's/^# \{0,1\}//'; exit 2 ;;
esac

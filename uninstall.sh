#!/usr/bin/env bash
set -euo pipefail
ROOT="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
# shellcheck source=lib/common.sh
. "$ROOT/lib/common.sh"

restore_latest_backup() {
  local f="$1" b
  b="$(compgen -G "${f}.bak-*" 2>/dev/null | sort | tail -1 || true)"
  [ -n "$b" ] || return 0
  cp "$b" "$f"; log "restored $f from $(basename "$b")"
}

# Allow sourcing for tests without executing main
[ "${1:-}" = "--lib-only" ] && return 0 2>/dev/null || true

main() {
  local purge=0; [ "${1:-}" = "--purge" ] && purge=1
  if [ -f "$ROOT/config.sh" ]; then
    # shellcheck source=/dev/null
    . "$ROOT/config.sh"
  else
    # shellcheck source=config.example.sh
    . "$ROOT/config.example.sh"
  fi
  local user; user="$(id -un)"
  local label="${LABEL:-com.${user}.${SESSION_NAME}}"
  launchctl bootout "gui/$(id -u)/$label" 2>/dev/null || true
  local tmux; tmux="$(detect_tmux)"
  "$tmux" kill-session -t "$SESSION_NAME" 2>/dev/null || true
  restore_latest_backup "$HOME/.claude/settings.json"
  restore_latest_backup "$HOME/.claude.json"
  restore_latest_backup "$HOME/Library/LaunchAgents/$label.plist"
  if [ "$purge" = 1 ]; then
    rm -f "$HOME/bin/$SESSION_NAME.sh" "$HOME/Library/LaunchAgents/$label.plist"
    log "purged start script + plist"
  fi
  log "uninstall done (plugins/caches preserved${purge:+; purged local files})"
}
main "$@"

#!/usr/bin/env bash
set -euo pipefail
ROOT="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
export ROOT
# shellcheck source=lib/common.sh
. "$ROOT/lib/common.sh"
# shellcheck source=lib/steps.sh
. "$ROOT/lib/steps.sh"
# shellcheck source=lib/verify.sh
. "$ROOT/lib/verify.sh"

usage() {
  cat <<EOF
claude-tg-bootstrap installer
Usage: ./install.sh [--dry-run] [--check] [--yes]
  --dry-run   Show actions without mutating the system
  --check     Run verification only and exit
  --yes       Non-interactive; read token from \$TELEGRAM_BOT_TOKEN
EOF
}

MODE=run
for a in "$@"; do case "$a" in
  --help|-h) usage; exit 0;;
  --dry-run) export DRY_RUN=1;;
  --check)   MODE=check;;
  --yes)     export NONINTERACTIVE=1;;
  *) die "unknown flag: $a (see --help)";;
esac; done

# config
if [ -f "$ROOT/config.sh" ]; then
  # shellcheck source=/dev/null
  . "$ROOT/config.sh"
else
  # shellcheck source=config.example.sh
  . "$ROOT/config.example.sh"
fi

TPL_USER="$(id -un)"; export TPL_USER
export TPL_HOME="$HOME"
# carry-forward (Task 5 review): call detect_tmux standalone first so a die()
# propagates — set -e is suppressed inside `var=$(...)` command substitution.
detect_tmux >/dev/null
TPL_TMUX="$(detect_tmux)"; export TPL_TMUX
export TPL_SESSION="$SESSION_NAME"
export TPL_LABEL="${LABEL:-com.${TPL_USER}.${SESSION_NAME}}"
export TPL_INTERVAL="$WATCHDOG_INTERVAL"

# carry-forward (Task 6 review): render_template does unescaped sed substitution,
# so derived values must not contain sed metacharacters.
case "$TPL_LABEL$TPL_SESSION" in
  *['|&']*) die "SESSION_NAME/LABEL must not contain '|' or '&'";;
esac
# carry-forward (Task 7 review): non-integer would yield an invalid plist
# (<integer>{{INTERVAL}}</integer>).
case "$TPL_INTERVAL" in
  ''|*[!0-9]*) die "WATCHDOG_INTERVAL must be a positive integer";;
esac

if [ "$MODE" = check ]; then verify_all; exit $?; fi

need python3; need claude
step_settings
step_trust
step_launchagent
step_plugins
step_bun
step_npx_warm
step_chromium
step_claudemd
step_token
print_manual_checklist
log "running verification"
verify_all || warn "verification reported failures — see above; safe to re-run ./install.sh"

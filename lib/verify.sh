# shellcheck shell=bash
VERIFY_FAILS="${VERIFY_FAILS:-0}"
verify_one() {
  local name="$1"; shift
  if "$@" >/dev/null 2>&1; then printf '  \033[1;32mPASS\033[0m %s\n' "$name"
  else printf '  \033[1;31mFAIL\033[0m %s\n' "$name"; VERIFY_FAILS=$((VERIFY_FAILS+1)); fi
}
verify_summary() {
  if [ "${VERIFY_FAILS:-0}" -ne 0 ]; then
    printf '\033[1;31m%s check(s) FAILED\033[0m\n' "$VERIFY_FAILS" >&2; return 1
  fi
  printf '\033[1;32mall checks PASS\033[0m\n'; return 0
}
verify_all() {
  : "${SETTINGS_JSON:=$HOME/.claude/settings.json}"
  : "${CLAUDE_JSON:=$HOME/.claude.json}"
  : "${MSPW:=$HOME/Library/Caches/ms-playwright}"
  : "${NPX_ROOT:=$HOME/.npm/_npx}"
  verify_one "settings channelsEnabled"  bash -c "python3 -c \"import json;assert json.load(open('$SETTINGS_JSON'))['channelsEnabled']\""
  verify_one "settings skipDangerousModePermissionPrompt" bash -c "python3 -c \"import json;assert json.load(open('$SETTINGS_JSON'))['skipDangerousModePermissionPrompt']\""
  verify_one "trust accepted" bash -c "python3 -c \"import json;assert json.load(open('$CLAUDE_JSON'))['projects']['${TPL_HOME:-$HOME}']['hasTrustDialogAccepted']\""
  verify_one "plist lint" plutil -lint "$TPL_HOME/Library/LaunchAgents/$TPL_LABEL.plist"
  verify_one "launchd run interval" bash -c "launchctl print gui/$(id -u)/$TPL_LABEL 2>/dev/null | grep -q 'run interval'"
  verify_one "npx @playwright/mcp cached" bash -c "compgen -G '$NPX_ROOT/*/node_modules/@playwright/mcp' >/dev/null"
  verify_one "npx context7 cached" bash -c "compgen -G '$NPX_ROOT/*/node_modules/@upstash/context7-mcp' >/dev/null"
  verify_one "chromium installed" bash -c "compgen -G '$MSPW/chromium-*/INSTALLATION_COMPLETE' >/dev/null"
  verify_one "tmux session listening" bash -c "$TPL_TMUX has-session -t $TPL_SESSION 2>/dev/null"
  verify_summary
}

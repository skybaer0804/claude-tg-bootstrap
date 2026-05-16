# shellcheck shell=bash
: "${SETTINGS_JSON:=$HOME/.claude/settings.json}"
: "${CLAUDE_JSON:=$HOME/.claude.json}"

step_settings() {
  if [ "${DRY_RUN:-0}" = 1 ]; then log "DRY: would patch $SETTINGS_JSON (channelsEnabled, skipDangerousModePermissionPrompt, enabledPlugins, extraKnownMarketplaces)"; return 0; fi
  mkdir -p "$(dirname "$SETTINGS_JSON")"
  [ -f "$SETTINGS_JSON" ] || echo '{}' > "$SETTINGS_JSON"
  backup_once "$SETTINGS_JSON" >/dev/null
  json_set   "$SETTINGS_JSON" '["channelsEnabled"]' 'true'
  json_set   "$SETTINGS_JSON" '["skipDangerousModePermissionPrompt"]' 'true'
  local ep='{}' p
  for p in "${PLUGINS[@]}"; do
    p="${p#(}"; p="${p%)}";
    ep="$(python3 -c 'import json,sys;d=json.loads(sys.argv[1]);d[sys.argv[2]]=True;print(json.dumps(d))' "$ep" "$p")"
  done
  json_merge "$SETTINGS_JSON" '["enabledPlugins"]' "$ep"
  local em="${EXTRA_MARKETPLACES_JSON}"; [ -z "$em" ] && em='{}'
  json_merge "$SETTINGS_JSON" '["extraKnownMarketplaces"]' "$em"
  log "settings.json patched"
}

step_trust() {
  if [ "${DRY_RUN:-0}" = 1 ]; then log "DRY: would set hasTrustDialogAccepted/hasCompletedProjectOnboarding for ${TPL_HOME:-$HOME}"; return 0; fi
  [ -f "$CLAUDE_JSON" ] || echo '{}' > "$CLAUDE_JSON"
  backup_once "$CLAUDE_JSON" >/dev/null
  json_set "$CLAUDE_JSON" "[\"projects\",\"${TPL_HOME:-$HOME}\",\"hasTrustDialogAccepted\"]" 'true'
  json_set "$CLAUDE_JSON" "[\"projects\",\"${TPL_HOME:-$HOME}\",\"hasCompletedProjectOnboarding\"]" 'true'
  log "workspace trust pre-accepted for ${TPL_HOME:-$HOME}"
}

: "${NPX_ROOT:=$HOME/.npm/_npx}"
: "${MSPW:=$HOME/Library/Caches/ms-playwright}"
DRY_RUN="${DRY_RUN:-0}"
run_cmd() { if [ "$DRY_RUN" = 1 ]; then log "DRY: $*"; else "$@"; fi; }

npx_pkg_present() {
  local pkg="$1"
  compgen -G "$NPX_ROOT/*/node_modules/$pkg" >/dev/null 2>&1
}
chromium_present() {
  compgen -G "$MSPW/chromium-*/INSTALLATION_COMPLETE" >/dev/null 2>&1
}

step_launchagent() {
  local bindir="$TPL_HOME/bin"
  local startsh="$bindir/$TPL_SESSION.sh"
  local plist="$TPL_HOME/Library/LaunchAgents/$TPL_LABEL.plist"
  run_cmd mkdir -p "$bindir" "$TPL_HOME/Library/LaunchAgents"
  if [ "$DRY_RUN" = 1 ]; then log "DRY: render+load $startsh and $plist"; return 0; fi
  render_template "$ROOT/templates/start.sh.tmpl" "$startsh"; chmod +x "$startsh"
  backup_once "$plist" >/dev/null
  render_template "$ROOT/templates/plist.tmpl" "$plist"
  plutil -lint "$plist" >/dev/null || die "rendered plist failed plutil -lint"
  launchctl bootout "gui/$(id -u)/$TPL_LABEL" 2>/dev/null || true
  launchctl bootstrap "gui/$(id -u)" "$plist" || die "launchctl bootstrap failed"
  log "LaunchAgent loaded with watchdog ($TPL_INTERVAL s)"
}

step_plugins() {
  local p have
  have="$(claude plugin list 2>/dev/null || true)"
  for p in "${PLUGINS[@]}"; do
    p="${p#(}"; p="${p%)}"
    if printf '%s\n' "$have" | grep -q "${p%@*}@"; then log "plugin present: $p";
    else run_cmd claude plugin install "$p" --scope user; fi
  done
}

step_bun() {
  if ! command -v bun >/dev/null 2>&1; then
    run_cmd bash -c 'curl -fsSL https://bun.sh/install | bash'
  fi
  local d; d="$(compgen -G "$HOME/.claude/plugins/cache/claude-plugins-official/telegram/*" 2>/dev/null | tail -1)"
  if [ -n "$d" ]; then run_cmd bash -c "cd '$d' && bun install"
  else warn "telegram plugin dir not found yet (re-run after step_plugins)"; fi
}

step_npx_warm() {
  local pkg
  for pkg in "@playwright/mcp@latest" "@upstash/context7-mcp"; do
    local base="${pkg%@latest}"
    if npx_pkg_present "$base"; then log "npx cached: $base"; continue; fi
    run_cmd perl -e 'alarm shift; exec @ARGV' 200 npx -y "$pkg" --help || true
  done
}

step_chromium() {
  if chromium_present; then log "chromium present (shared cache)"; return 0; fi
  local cli
  cli="$(compgen -G "$NPX_ROOT/*/node_modules/.bin/playwright" 2>/dev/null | tail -1)"
  [ -n "$cli" ] || { warn "playwright CLI not in npx cache yet; run step_npx_warm first"; return 0; }
  run_cmd "$cli" install chromium
}

step_claudemd() {
  local f="$TPL_HOME/CLAUDE.md"
  if [ "$DRY_RUN" = 1 ]; then log "DRY: render $f"; return 0; fi
  [ -f "$f" ] && backup_once "$f" >/dev/null
  render_template "$ROOT/templates/CLAUDE.md.tmpl" "$f"
  log "$f written"
}

step_token() {
  local envf="$HOME/.claude/channels/telegram/.env"
  if [ -f "$envf" ] && grep -q TELEGRAM_BOT_TOKEN "$envf"; then log "telegram token present"; return 0; fi
  mkdir -p "$(dirname "$envf")"
  local tok="${TELEGRAM_BOT_TOKEN:-}"
  if [ -z "$tok" ]; then
    [ "${NONINTERACTIVE:-0}" = 1 ] && { warn "no TELEGRAM_BOT_TOKEN and --yes given; skipping token (set it later)"; return 0; }
    [ "${DRY_RUN:-0}" = 1 ] && { log "DRY: would prompt for telegram bot token"; return 0; }
    read -r -s -p "Telegram bot token (from @BotFather): " tok; echo
  fi
  [ -n "$tok" ] || { warn "empty token; skipping"; return 0; }
  printf 'TELEGRAM_BOT_TOKEN=%s\n' "$tok" > "$envf"; chmod 600 "$envf"
  log "token written to $envf (chmod 600)"
}

print_manual_checklist() {
  cat >&2 <<EOF

  ── Manual steps (security boundary — cannot be automated) ──
  1. Telegram pairing: send /start to your bot, then in a Claude session run
       /telegram:access policy allowlist
  2. Claude login: if not logged in, run \`claude\` once and authenticate.
  3. Re-run \`./install.sh --check\` after the session is up to confirm PASS.
EOF
}

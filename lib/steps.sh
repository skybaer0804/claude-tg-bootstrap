# shellcheck shell=bash
: "${SETTINGS_JSON:=$HOME/.claude/settings.json}"
: "${CLAUDE_JSON:=$HOME/.claude.json}"

step_settings() {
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
  [ -f "$CLAUDE_JSON" ] || echo '{}' > "$CLAUDE_JSON"
  backup_once "$CLAUDE_JSON" >/dev/null
  json_set "$CLAUDE_JSON" "[\"projects\",\"${TPL_HOME:-$HOME}\",\"hasTrustDialogAccepted\"]" 'true'
  json_set "$CLAUDE_JSON" "[\"projects\",\"${TPL_HOME:-$HOME}\",\"hasCompletedProjectOnboarding\"]" 'true'
  log "workspace trust pre-accepted for ${TPL_HOME:-$HOME}"
}

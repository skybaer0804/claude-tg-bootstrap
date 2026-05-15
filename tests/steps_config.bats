setup() { TMP="$(mktemp -d)"; export BACKUP_STAMP=ts; }
teardown() { rm -rf "$TMP"; }

@test "step_settings sets flags and merges plugins/marketplaces, idempotent" {
  echo '{"theme":"dark"}' > "$TMP/settings.json"
  run bash -c ". lib/common.sh; . lib/steps.sh; SETTINGS_JSON='$TMP/settings.json' PLUGINS=('telegram@claude-plugins-official') EXTRA_MARKETPLACES_JSON='{\"m\":{\"x\":1}}' step_settings; step_settings"
  [ "$status" -eq 0 ]
  run python3 -c "import json;d=json.load(open('$TMP/settings.json'));print(d['theme'],d['channelsEnabled'],d['skipDangerousModePermissionPrompt'],d['enabledPlugins']['telegram@claude-plugins-official'])"
  [ "$output" = "dark True True True" ]
  [ -f "$TMP/settings.json.bak-ts" ]
}

@test "step_trust sets hasTrustDialogAccepted for HOME project" {
  echo '{}' > "$TMP/claude.json"
  bash -c ". lib/common.sh; . lib/steps.sh; CLAUDE_JSON='$TMP/claude.json' TPL_HOME=/Users/zzz step_trust"
  run python3 -c "import json;print(json.load(open('$TMP/claude.json'))['projects']['/Users/zzz']['hasTrustDialogAccepted'])"
  [ "$output" = "True" ]
}

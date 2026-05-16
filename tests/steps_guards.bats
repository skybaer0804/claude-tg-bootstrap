setup() { TMP="$(mktemp -d)"; }
teardown() { rm -rf "$TMP"; }

@test "npx_pkg_present true when node_modules dir exists" {
  mkdir -p "$TMP/_npx/h/node_modules/@playwright/mcp"
  run bash -c ". lib/common.sh; . lib/steps.sh; NPX_ROOT='$TMP/_npx' npx_pkg_present '@playwright/mcp'"
  [ "$status" -eq 0 ]
  run bash -c ". lib/common.sh; . lib/steps.sh; NPX_ROOT='$TMP/_npx' npx_pkg_present '@upstash/context7-mcp'"
  [ "$status" -ne 0 ]
}

@test "chromium_present true only with INSTALLATION_COMPLETE" {
  mkdir -p "$TMP/ms/chromium-1224"
  run bash -c ". lib/common.sh; . lib/steps.sh; MSPW='$TMP/ms' chromium_present"
  [ "$status" -ne 0 ]
  : > "$TMP/ms/chromium-1224/INSTALLATION_COMPLETE"
  run bash -c ". lib/common.sh; . lib/steps.sh; MSPW='$TMP/ms' chromium_present"
  [ "$status" -eq 0 ]
}

@test "step_launchagent in DRY_RUN does not call launchctl" {
  run bash -c ". lib/common.sh; . lib/steps.sh; DRY_RUN=1 TPL_HOME='$TMP' TPL_SESSION=s TPL_LABEL=com.t.s TPL_INTERVAL=60 TPL_TMUX=/bin/echo step_launchagent 2>&1"
  [ "$status" -eq 0 ]
  [[ "$output" == *"DRY"* ]]
}

@test "step_settings honors DRY_RUN (no mutation)" {
  echo '{"theme":"dark"}' > "$TMP/s.json"
  run bash -c ". lib/common.sh; . lib/steps.sh; DRY_RUN=1 SETTINGS_JSON='$TMP/s.json' PLUGINS=('telegram@claude-plugins-official') step_settings 2>&1"
  [ "$status" -eq 0 ]
  [[ "$output" == *"DRY"* ]]
  [ "$(cat "$TMP/s.json")" = '{"theme":"dark"}' ]
}

@test "step_trust honors DRY_RUN (no mutation)" {
  echo '{}' > "$TMP/c.json"
  run bash -c ". lib/common.sh; . lib/steps.sh; DRY_RUN=1 CLAUDE_JSON='$TMP/c.json' TPL_HOME=/Users/zzz step_trust 2>&1"
  [ "$status" -eq 0 ]
  [[ "$output" == *"DRY"* ]]
  [ "$(cat "$TMP/c.json")" = '{}' ]
}

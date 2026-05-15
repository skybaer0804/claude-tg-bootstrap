setup() { TMP="$(mktemp -d)"; }
teardown() { rm -rf "$TMP"; }

@test "plist renders valid xml with watchdog interval" {
  bash -c ". lib/common.sh; TPL_TMUX=/opt/homebrew/bin/tmux TPL_HOME=/Users/y TPL_LABEL=com.y.claude-tg TPL_SESSION=claude-tg TPL_INTERVAL=60 render_template templates/plist.tmpl '$TMP/p.plist'"
  run plutil -lint "$TMP/p.plist"
  [ "$status" -eq 0 ]
  grep -q '<key>StartInterval</key>' "$TMP/p.plist"
  grep -q '<integer>60</integer>' "$TMP/p.plist"
  grep -q '<key>RunAtLoad</key>' "$TMP/p.plist"
}

@test "start script has idempotent has-session guard and cd ~" {
  bash -c ". lib/common.sh; TPL_TMUX=/opt/homebrew/bin/tmux TPL_HOME=/Users/y TPL_LABEL=l TPL_SESSION=claude-tg TPL_INTERVAL=60 render_template templates/start.sh.tmpl '$TMP/s.sh'"
  grep -q 'has-session -t claude-tg' "$TMP/s.sh"
  grep -q 'cd ~' "$TMP/s.sh"
  run bash -n "$TMP/s.sh"
  [ "$status" -eq 0 ]
}

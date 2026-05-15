# config.example.sh — copy to config.sh to override. All values optional.
# SESSION_NAME : tmux session + start script base name
SESSION_NAME="${SESSION_NAME:-claude-tg}"
# LABEL : LaunchAgent label (defaults to com.<user>.<session> if unset)
LABEL="${LABEL:-}"
# WATCHDOG_INTERVAL : seconds between launchd self-heal runs
WATCHDOG_INTERVAL="${WATCHDOG_INTERVAL:-60}"
# PLUGINS : plugin@marketplace list. telegram is mandatory.
PLUGINS=(
  "telegram@claude-plugins-official"
  "superpowers@claude-plugins-official"
  "context7@claude-plugins-official"
  "superpowers-chrome@superpowers-marketplace"
  "playwright@claude-plugins-official"
)
# Extra marketplaces to register in settings.json (name -> github repo)
EXTRA_MARKETPLACES_JSON='{"superpowers-marketplace":{"source":{"source":"github","repo":"obra/superpowers-marketplace"}}}'

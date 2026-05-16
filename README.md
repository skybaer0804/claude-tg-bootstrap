# claude-tg-bootstrap

Idempotent macOS installer that reproduces a Telegram-channel + bypass-permissions
Claude Code session that auto-starts on boot and self-heals via a launchd watchdog.

## Prerequisites

- macOS (Apple Silicon or Intel), Homebrew, `tmux`, `python3`, `claude` CLI logged in
- A Telegram bot token from [@BotFather](https://t.me/BotFather)

## Install

```bash
git clone https://github.com/skybaer0804/claude-tg-bootstrap
cd claude-tg-bootstrap
./install.sh            # idempotent + self-verifying; safe to re-run
./install.sh --dry-run  # preview without changes
./install.sh --check    # verification only
```

Override defaults by copying `config.example.sh` to `config.sh`
(`SESSION_NAME`, `LABEL`, `WATCHDOG_INTERVAL`, `PLUGINS`).

## Manual steps (security boundary — not automatable)

1. **Bot token** — `install.sh` prompts once (or set `TELEGRAM_BOT_TOKEN` + `--yes`).
2. **Telegram pairing** — send `/start` to your bot, then run
   `/telegram:access policy allowlist` in a Claude session.
3. **Claude login** — run `claude` once if not authenticated.

## What it guarantees

LaunchAgent with `RunAtLoad` + `StartInterval` watchdog; workspace trust
pre-accepted; channel/dangerous-mode prompts skipped; required plugins + Bun;
warmed `npx` caches (`@playwright/mcp`, `@upstash/context7-mcp`);
version-matched Chromium in the shared Playwright cache.

## Rollback

```bash
./uninstall.sh          # bootout, kill session, restore *.bak-*
./uninstall.sh --purge  # also remove start script + plist
```

## Troubleshooting

| Symptom | Cause / Fix |
|---------|-------------|
| Boot stalls at trust dialog | `hasTrustDialogAccepted` not set — re-run `./install.sh` |
| `N MCP servers failed` at boot | `npx` cold start — re-run; caches warm on first success |
| Bot dies and stays dead | LaunchAgent missing `StartInterval` — re-run `./install.sh` |
| `launchctl load` deprecated warning | This tool uses `bootout`/`bootstrap`; ignore older docs |
| Playwright browser missing | Run `./install.sh --check`; step_chromium installs to shared cache |

## Development

Tests use [bats-core](https://github.com/bats-core/bats-core) and `shellcheck`
(`brew install bats-core shellcheck`).

```bash
bats tests/                                  # run all tests
shellcheck -x install.sh uninstall.sh lib/*.sh
```

> Run `bats` from the repository root. The test files source `lib/*.sh` and
> read `templates/` via paths relative to the working directory, so invoking
> them from elsewhere will fail with `No such file or directory`.

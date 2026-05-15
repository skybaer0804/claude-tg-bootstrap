# claude-tg-bootstrap — Design Spec

- Date: 2026-05-15
- Status: Approved design, pending spec review → writing-plans
- Owner repo: `https://github.com/skybaer0804/claude-tg-bootstrap` (public)
- Related: `skybaer0804/nova-skills` → `skills/agent-telegram` (thin-skill rewrite)

## 1. Problem

A working "Telegram channel + bypass-permissions Claude Code session, auto-start
on boot, self-healing watchdog" setup exists on one MacBook. It must be
reproduced on a Mac mini and shared with teammates **without walking through and
reviewing each step interactively every time**.

An existing `nova-skills/agent-telegram` skill documents part of this as prose,
but it is incomplete ("missing teeth"):

- No workspace **trust dialog** handling (`hasTrustDialogAccepted`) — only
  covers the `channelsEnabled` consent prompt. A fresh LaunchAgent-spawned
  session blocks on the trust dialog with nobody to answer it.
- **No watchdog**: LaunchAgent uses `RunAtLoad` only, no `StartInterval`. If the
  bot dies it stays dead until reboot.
- No MCP `npx` cache warming → cold-start "MCP servers failed" on first boot.
- No version-matched Playwright Chromium pre-install.
- Uses deprecated `launchctl load` instead of `bootout`/`bootstrap`.
- No idempotency or verification — it is prose steps, not a re-runnable installer.

Root cause of the "gappy skill" problem: **prose skills are re-interpreted by
Claude every run, so they drift.** Deterministic machine provisioning needs an
executable, idempotent source of truth; the skill/README must only *point at*
it, never duplicate it.

## 2. Goal & Non-Goals

**Goal.** A generic, parameterized, reviewable, idempotent installer that
reproduces the full setup on a fresh macOS machine with near-zero interaction,
self-verifies, and is safe to re-run. Distributed as a public repo with a thin
pointer skill in nova-skills.

**Non-Goals.**

- Not zero-interaction. Three per-machine secrets are an irreducible security
  boundary and are *guided*, never automated:
  1. Telegram **bot token**
  2. Telegram **chat pairing / allowlist approval**
  3. **Claude login** (`oauthAccount`)
  Automating pairing approval is explicitly forbidden (message-driven approval
  is the exact shape of a prompt-injection attack).
- Not applied to the Mac mini in this iteration — build repo + skill design
  only; Mac mini run happens later.
- Not Linux/Windows — macOS (Apple Silicon + Intel) only.

**Success criteria.** On a fresh macOS machine, after `./install.sh` plus the
three guided manual steps, `verify.sh` reports all checks PASS and the Telegram
bot is listening, auto-starts on reboot without any dialog, and self-heals
within the watchdog interval if killed.

## 3. Architecture

Single source of truth = idempotent `install.sh`. Skill and README point at it
and never duplicate implementation, structurally preventing drift.

```
claude-tg-bootstrap/
├── README.md                 # human doc: prereqs · one-liner · manual 3 steps · troubleshoot · rollback
├── install.sh                # entry point (idempotent, self-verifying)
├── uninstall.sh              # rollback (bootout · restore backups · --purge)
├── config.example.sh         # overridable: SESSION_NAME, plugin list, WATCHDOG_INTERVAL, LABEL
├── lib/
│   ├── common.sh             # logging, idempotent JSON patch (python), checks, backup-once
│   ├── steps.sh              # one function per provisioning step
│   └── verify.sh             # post-install verification → PASS/FAIL table
└── templates/
    ├── start-claude-tg.sh.tmpl
    ├── com.LABEL.claude-tg.plist.tmpl
    └── CLAUDE.md.tmpl
```

### 3.1 Units & responsibilities

| Unit | Does | Depends on |
|------|------|------------|
| `install.sh` | Orchestrates: parse config, run steps in order, run verify, print report | `lib/*` |
| `lib/common.sh` | `log`, `die`, `backup_once <file>`, `json_set <file> <python-path-expr> <value>`, `need <cmd>` | python3, macOS |
| `lib/steps.sh` | `step_launchagent`, `step_settings`, `step_trust`, `step_plugins`, `step_bun`, `step_npx_warm`, `step_chromium`, `step_claudemd`, `step_token`, `step_pairing_hint` | common.sh, templates |
| `lib/verify.sh` | Re-check every guarantee; exit≠0 on any FAIL | common.sh |
| templates | Rendered with detected `$USER`/`$HOME`/tmux path/`LABEL`/`SESSION_NAME` | — |

Each step is independently runnable and idempotent: re-running `install.sh`
converges to the same state and is a safe no-op when already provisioned.

## 4. install.sh behavior (all steps idempotent, single timestamped backup before first mutation)

1. **Autodetect**: `$USER`, `$HOME`; tmux path via `brew --prefix`
   (Apple Silicon `/opt/homebrew` vs Intel `/usr/local`); arch. Load
   `config.sh` if present, else `config.example.sh` defaults. Defaults:
   `SESSION_NAME=claude-tg`, `LABEL=com.<user>.claude-tg`,
   `WATCHDOG_INTERVAL=60`, and plugin list =
   `telegram@claude-plugins-official`, `superpowers@claude-plugins-official`,
   `context7@claude-plugins-official`, `superpowers-chrome@superpowers-marketplace`,
   `playwright@claude-plugins-official` (telegram is mandatory; the rest are
   the golden-setup default and overridable in `config.sh`).
2. **LaunchAgent + start script**: render templates → `~/bin/<start>.sh`
   (idempotent `tmux has-session` guard, `cd ~`) and
   `~/Library/LaunchAgents/<LABEL>.plist` with `RunAtLoad` **and**
   `StartInterval=<WATCHDOG_INTERVAL default 60>`. Validate with
   `plutil -lint`. Reload with `launchctl bootout` (ignore "not found") then
   `launchctl bootstrap gui/$(id -u)` — never deprecated `load`.
   Rationale: start script spawns a detached tmux session and exits, so
   `KeepAlive` would loop-respawn it; `StartInterval` + idempotent script is
   the correct watchdog (resurrects a dead bot within the interval).
3. **settings.json patch** (`~/.claude/settings.json`, python load-modify-write,
   set keys only, never clobber): `channelsEnabled=true`,
   `skipDangerousModePermissionPrompt=true`, merge `enabledPlugins`,
   merge `extraKnownMarketplaces`.
4. **claude.json patch** (`~/.claude.json`):
   `projects[$HOME].hasTrustDialogAccepted=true` and
   `hasCompletedProjectOnboarding=true` → kills the workspace trust dialog that
   blocks unattended boot.
5. **Plugins**: for each in plugin list, guard with `claude plugin list`, else
   `claude plugin install <name>@<marketplace> --scope user`.
6. **Bun**: if absent, `curl -fsSL https://bun.sh/install | bash`; then
   `bun install` in the telegram plugin cache dir.
7. **npx cache warm**: `@playwright/mcp@latest`, `@upstash/context7-mcp`.
   Skip if `~/.npm/_npx/*/node_modules/<pkg>` already present. macOS has no
   `timeout`; bound each warm with `perl -e 'alarm shift; exec @ARGV' <sec> …`.
8. **Chromium**: use the `@playwright/mcp`-bundled, version-matched
   `playwright` CLI to `install chromium` into the **default shared cache**
   (`~/Library/Caches/ms-playwright`). Do **not** set
   `PLAYWRIGHT_BROWSERS_PATH=0` (that installs into the npx node_modules dir,
   which the bot — invoked as plain `npx @playwright/mcp@latest` — never reads).
   Skip if `chromium-<rev>/INSTALLATION_COMPLETE` present.
9. **~/CLAUDE.md**: render context (start command, LABEL, role) so every
   LaunchAgent-spawned session understands why it exists.
10. **Token + pairing hint** (guided, not automated): see §5.
11. **verify**: run `lib/verify.sh`; print PASS/FAIL table; exit≠0 on any FAIL.

## 5. Irreducible manual steps (installer guides, never automates)

- **Bot token**: if `~/.claude/channels/telegram/.env` is missing or lacks the
  token, prompt with `read -s` (or accept `TELEGRAM_BOT_TOKEN` env for
  non-interactive CI). Write `chmod 600`. Never committed; `.env` git-ignored.
- **access.json**: write with `dmPolicy:"pairing"` initially, or `allowlist`
  if the user supplies their Telegram numeric ID (prompt/env). Installer prints
  a post-install checklist: send `/start` to the bot, then run
  `/telegram:access policy allowlist`.
- **Claude login**: detect `oauthAccount` in `~/.claude.json`; if absent,
  instruct the user to run `claude` once to log in. Cannot be automated.

## 6. Verification & rollback

`lib/verify.sh` re-checks every guarantee and prints a PASS/FAIL table; any
FAIL → exit≠0:

- tmux session alive and pane shows "Listening for channel messages"
- `launchctl print` shows `run interval` and `runatload`; `plutil -lint` OK
- `~/.claude.json` `hasTrustDialogAccepted=true`
- settings.json keys present (`channelsEnabled`,
  `skipDangerousModePermissionPrompt`)
- `~/.npm/_npx/*/node_modules/{@playwright/mcp,@upstash/context7-mcp}` present
- `~/Library/Caches/ms-playwright/chromium-*/INSTALLATION_COMPLETE` present
- `claude plugin list` contains the expected plugins

`uninstall.sh`: `launchctl bootout`, `tmux kill-session`, restore `*.bak-*`
for settings.json/claude.json/plist if present. Plugins and caches are harmless
and preserved unless `--purge` is given.

## 7. nova-skills `agent-telegram` thin-skill rewrite

Replace hand-coded implementation prose (start script / plist / settings JSON
blocks) with a pointer: "Provisioning is deterministic — do not hand-execute.
`git clone https://github.com/skybaer0804/claude-tg-bootstrap && cd
claude-tg-bootstrap && ./install.sh`. It is idempotent and self-verifying."

Keep and improve: the two-approaches concept table; the irreducible manual 3
steps; the **Common Mistakes** table — augmented with the lessons learned:
trust dialog, watchdog absence, npx cold-start, `PLAYWRIGHT_BROWSERS_PATH=0`
pitfall, deprecated `launchctl load`, Apple Silicon vs Intel homebrew path.

**Constraint (nova-skills CLAUDE.md).** Skill edits require the
RED-GREEN-REFACTOR TDD process with baseline evidence: run a pressure scenario
*without* the change and document verbatim failure, make the minimal change,
re-run and verify zero new rationalizations. The implementation plan must
include this as a discrete, evidenced workstream — not a "just edit the file"
step. The rewritten skill must remain generic, language-agnostic, with a
triggering-condition-only description and no machine-specific paths.

## 8. Delivery tracks

- **Track A** — new public repo `skybaer0804/claude-tg-bootstrap`:
  `install.sh`, `uninstall.sh`, `lib/*`, `templates/*`, `config.example.sh`,
  README, this spec.
- **Track B** — PR to `skybaer0804/nova-skills` rewriting
  `skills/agent-telegram/SKILL.md` (TDD'd per §7).

Mac mini application is explicitly out of scope for this iteration.

## 9. Open risks

- `claude.json` is rewritten by running Claude sessions; an external patch can
  race a session's own write. Mitigation: idempotent re-run + verify; document
  that a final verify should run after the target session has started.
- Intel Mac mini path differences (`/usr/local` vs `/opt/homebrew`) — covered
  by `brew --prefix` autodetection; must be tested on both arches before the
  skill claims macOS-generic support.
- `@playwright/mcp@latest` may bump the pinned Playwright/Chromium revision over
  time; the version-matched-CLI approach handles this, but verify must check the
  revision the *currently resolved* mcp expects, not a hardcoded number.

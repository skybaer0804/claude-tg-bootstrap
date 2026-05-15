# claude-tg-bootstrap Implementation Plan (Track A)

> **For agentic workers:** REQUIRED SUB-SKILL: Use superpowers:subagent-driven-development (recommended) or superpowers:executing-plans to implement this plan task-by-task. Steps use checkbox (`- [ ]`) syntax for tracking.

**Goal:** Build an idempotent, self-verifying macOS installer that reproduces the "Telegram channel + bypass-permissions Claude Code, auto-start + watchdog" setup, distributed as the public repo `skybaer0804/claude-tg-bootstrap`.

**Architecture:** Single source of truth = `install.sh`, composed of pure testable helpers in `lib/common.sh`, side-effectful step functions in `lib/steps.sh`, and a `lib/verify.sh` PASS/FAIL gate. Templates rendered with autodetected machine values. Pure helpers are TDD'd with `bats`; all scripts pass `shellcheck`; the whole installer is validated by an idempotency integration test on the already-provisioned MacBook (re-run must be a safe no-op with verify PASS).

**Tech Stack:** Bash (zsh-targeted scripts), `python3` (stdlib JSON, present on macOS), `bats-core` (unit tests), `shellcheck` (lint), `launchctl`/`tmux`/`plutil` (macOS), `claude` CLI, `npx`.

**Scope:** Track A only (the repo + installer). Track B (nova-skills `agent-telegram` thin-skill rewrite, governed by nova-skills CLAUDE.md RED-GREEN-REFACTOR skill-TDD) is a **separate follow-up plan** and is out of scope here. Mac mini application is out of scope (spec §2 non-goal).

Repo root: `/Users/nowonjae/Desktop/claude-tg-bootstrap` (git, branch `master`, 2 commits: spec + self-review).

---

## File Structure

| File | Responsibility |
|------|----------------|
| `.gitignore` | Ignore `.env`, macOS noise, test tmp |
| `config.example.sh` | Overridable defaults: `SESSION_NAME`, `LABEL`, `WATCHDOG_INTERVAL`, `PLUGINS[]` |
| `lib/common.sh` | Pure helpers: `log/warn/die/need`, `backup_once`, `json_set`, `json_merge`, `detect_brew_prefix`, `detect_tmux`, `render_template` |
| `lib/steps.sh` | `step_launchagent`, `step_settings`, `step_trust`, `step_plugins`, `step_bun`, `step_npx_warm`, `step_chromium`, `step_claudemd`, `step_token`, `print_manual_checklist` |
| `lib/verify.sh` | `verify_all` → PASS/FAIL table, exit≠0 on any FAIL |
| `templates/start.sh.tmpl` | Idempotent tmux launcher (rendered to `~/bin/<SESSION>.sh`) |
| `templates/plist.tmpl` | LaunchAgent: `RunAtLoad` + `StartInterval` |
| `templates/CLAUDE.md.tmpl` | Session-purpose context doc |
| `install.sh` | Orchestrator; flags `--dry-run`, `--check`, `--yes` |
| `uninstall.sh` | `launchctl bootout`, kill session, restore `*.bak-*`, `--purge` |
| `README.md` | Human doc: prereqs, one-liner, manual 3 steps, troubleshoot, rollback |
| `tests/*.bats` | Unit tests for pure helpers + verify fixtures |

Variable placeholders in templates use `{{NAME}}` form: `{{TMUX}}`, `{{HOME}}`, `{{LABEL}}`, `{{SESSION}}`, `{{INTERVAL}}`.

`json_set`/`json_merge` address keys via a **JSON array** argument (not dot-split) because real keys contain slashes (e.g. `projects` → `/Users/nowonjae`).

---

## Task 1: Repo scaffold + dev tooling

**Files:**
- Create: `/Users/nowonjae/Desktop/claude-tg-bootstrap/.gitignore`
- Create: `/Users/nowonjae/Desktop/claude-tg-bootstrap/config.example.sh`

- [ ] **Step 1: Install test tooling**

Run:
```bash
brew install bats-core shellcheck
```
Expected: both install (or "already installed").

- [ ] **Step 2: Verify tooling**

Run:
```bash
bats --version && shellcheck --version | head -2
```
Expected: bats prints `Bats 1.x`; shellcheck prints a version line.

- [ ] **Step 3: Write `.gitignore`**

```gitignore
# secrets — never commit
.env
*.env

# macOS
.DS_Store

# test tmp
tests/.tmp/
*.bak-*
```

- [ ] **Step 4: Write `config.example.sh`**

```bash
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
```

- [ ] **Step 5: Commit**

```bash
cd /Users/nowonjae/Desktop/claude-tg-bootstrap
git add .gitignore config.example.sh
git commit -m "chore: repo scaffold + config defaults"
```

---

## Task 2: `lib/common.sh` — logging & `need`

**Files:**
- Create: `lib/common.sh`
- Test: `tests/common_logging.bats`

- [ ] **Step 1: Write the failing test**

`tests/common_logging.bats`:
```bash
setup() { load_lib() { . "${BATS_TEST_DIRNAME}/../lib/common.sh"; }; }

@test "log writes to stderr with prefix" {
  load_lib
  run bash -c '. lib/common.sh; log hello 2>&1'
  [ "$status" -eq 0 ]
  [[ "$output" == *"[bootstrap]"* ]]
  [[ "$output" == *"hello"* ]]
}

@test "die exits non-zero with message" {
  run bash -c '. lib/common.sh; die boom 2>&1'
  [ "$status" -ne 0 ]
  [[ "$output" == *"boom"* ]]
}

@test "need succeeds for existing command, fails for missing" {
  run bash -c '. lib/common.sh; need bash'
  [ "$status" -eq 0 ]
  run bash -c '. lib/common.sh; need definitely_not_a_cmd_xyz 2>&1'
  [ "$status" -ne 0 ]
}
```

- [ ] **Step 2: Run test, verify it fails**

Run: `cd /Users/nowonjae/Desktop/claude-tg-bootstrap && bats tests/common_logging.bats`
Expected: FAIL (`lib/common.sh` does not exist).

- [ ] **Step 3: Write minimal implementation**

`lib/common.sh`:
```bash
# shellcheck shell=bash
log()  { printf '\033[1;34m[bootstrap]\033[0m %s\n' "$*" >&2; }
warn() { printf '\033[1;33m[warn]\033[0m %s\n' "$*" >&2; }
die()  { printf '\033[1;31m[fail]\033[0m %s\n'  "$*" >&2; exit 1; }
need() { command -v "$1" >/dev/null 2>&1 || die "required command not found: $1"; }
```

- [ ] **Step 4: Run test, verify it passes**

Run: `bats tests/common_logging.bats`
Expected: 3 tests PASS.

- [ ] **Step 5: Commit**

```bash
git add lib/common.sh tests/common_logging.bats
git commit -m "feat: common.sh logging + need helpers (TDD)"
```

---

## Task 3: `lib/common.sh` — `backup_once`

**Files:**
- Modify: `lib/common.sh` (append)
- Test: `tests/common_backup.bats`

- [ ] **Step 1: Write the failing test**

`tests/common_backup.bats`:
```bash
setup() { TMP="$(mktemp -d)"; export BACKUP_STAMP=teststamp; }
teardown() { rm -rf "$TMP"; }

@test "backup_once creates one .bak and is idempotent" {
  printf 'v1' > "$TMP/f"
  run bash -c ". lib/common.sh; backup_once '$TMP/f'"
  [ "$status" -eq 0 ]
  [ -f "$TMP/f.bak-teststamp" ]
  [ "$(cat "$TMP/f.bak-teststamp")" = v1 ]
  printf 'v2' > "$TMP/f"
  bash -c ". lib/common.sh; backup_once '$TMP/f'"
  # backup must NOT be overwritten on second call (same stamp)
  [ "$(cat "$TMP/f.bak-teststamp")" = v1 ]
}

@test "backup_once is a no-op for missing file" {
  run bash -c ". lib/common.sh; backup_once '$TMP/nope'"
  [ "$status" -eq 0 ]
}
```

- [ ] **Step 2: Run test, verify it fails**

Run: `bats tests/common_backup.bats`
Expected: FAIL (`backup_once` not defined).

- [ ] **Step 3: Write minimal implementation** (append to `lib/common.sh`)

```bash
BACKUP_STAMP="${BACKUP_STAMP:-$(date +%Y%m%d-%H%M%S)}"
backup_once() {
  local f="$1" b
  [ -f "$f" ] || return 0
  b="${f}.bak-${BACKUP_STAMP}"
  [ -f "$b" ] || cp "$f" "$b"
  printf '%s\n' "$b"
}
```

- [ ] **Step 4: Run test, verify it passes**

Run: `bats tests/common_backup.bats`
Expected: 2 tests PASS.

- [ ] **Step 5: Commit**

```bash
git add lib/common.sh tests/common_backup.bats
git commit -m "feat: backup_once (TDD)"
```

---

## Task 4: `lib/common.sh` — `json_set` & `json_merge`

**Files:**
- Modify: `lib/common.sh` (append)
- Test: `tests/common_json.bats`

- [ ] **Step 1: Write the failing test**

`tests/common_json.bats`:
```bash
setup() { TMP="$(mktemp -d)"; }
teardown() { rm -rf "$TMP"; }

@test "json_set creates nested key with slash in key name" {
  echo '{}' > "$TMP/j"
  bash -c ". lib/common.sh; json_set '$TMP/j' '[\"projects\",\"/Users/x\",\"hasTrustDialogAccepted\"]' 'true'"
  run python3 -c "import json;print(json.load(open('$TMP/j'))['projects']['/Users/x']['hasTrustDialogAccepted'])"
  [ "$output" = "True" ]
}

@test "json_set is idempotent and preserves siblings" {
  printf '{"a":1,"projects":{"p":{"keep":9}}}' > "$TMP/j"
  bash -c ". lib/common.sh; json_set '$TMP/j' '[\"projects\",\"p\",\"x\"]' '5'"
  bash -c ". lib/common.sh; json_set '$TMP/j' '[\"projects\",\"p\",\"x\"]' '5'"
  run python3 -c "import json;d=json.load(open('$TMP/j'));print(d['a'],d['projects']['p']['keep'],d['projects']['p']['x'])"
  [ "$output" = "1 9 5" ]
}

@test "json_merge merges into a dict node without clobbering" {
  printf '{"enabledPlugins":{"old@m":true}}' > "$TMP/j"
  bash -c ". lib/common.sh; json_merge '$TMP/j' '[\"enabledPlugins\"]' '{\"new@m\":true}'"
  run python3 -c "import json;d=json.load(open('$TMP/j'))['enabledPlugins'];print(sorted(d.keys()))"
  [ "$output" = "['new@m', 'old@m']" ]
}

@test "json_set creates file when absent" {
  bash -c ". lib/common.sh; json_set '$TMP/new.json' '[\"k\"]' '\"v\"'"
  run python3 -c "import json;print(json.load(open('$TMP/new.json'))['k'])"
  [ "$output" = "v" ]
}
```

- [ ] **Step 2: Run test, verify it fails**

Run: `bats tests/common_json.bats`
Expected: FAIL (`json_set`/`json_merge` not defined).

- [ ] **Step 3: Write minimal implementation** (append to `lib/common.sh`)

```bash
# json_set <file> <keys-json-array> <value-json>
json_set() {
  python3 - "$1" "$2" "$3" <<'PY'
import json, os, sys
file, keys, value = sys.argv[1], json.loads(sys.argv[2]), sys.argv[3]
data = {}
if os.path.exists(file) and os.path.getsize(file) > 0:
    with open(file) as fh: data = json.load(fh)
node = data
for k in keys[:-1]:
    nxt = node.get(k)
    if not isinstance(nxt, dict): nxt = {}; node[k] = nxt
    node = nxt
node[keys[-1]] = json.loads(value)
tmp = file + ".tmp"
with open(tmp, "w") as fh: json.dump(data, fh, indent=2, ensure_ascii=False)
os.replace(tmp, file)
PY
}

# json_merge <file> <keys-json-array> <object-json>  (dict.update at addressed node)
json_merge() {
  python3 - "$1" "$2" "$3" <<'PY'
import json, os, sys
file, keys, obj = sys.argv[1], json.loads(sys.argv[2]), json.loads(sys.argv[3])
data = {}
if os.path.exists(file) and os.path.getsize(file) > 0:
    with open(file) as fh: data = json.load(fh)
node = data
for k in keys:
    nxt = node.get(k)
    if not isinstance(nxt, dict): nxt = {}; node[k] = nxt
    node = nxt
node.update(obj)
tmp = file + ".tmp"
with open(tmp, "w") as fh: json.dump(data, fh, indent=2, ensure_ascii=False)
os.replace(tmp, file)
PY
}
```

- [ ] **Step 4: Run test, verify it passes**

Run: `bats tests/common_json.bats`
Expected: 4 tests PASS.

- [ ] **Step 5: Commit**

```bash
git add lib/common.sh tests/common_json.bats
git commit -m "feat: json_set/json_merge atomic idempotent JSON patch (TDD)"
```

---

## Task 5: `lib/common.sh` — `detect_brew_prefix` / `detect_tmux`

**Files:**
- Modify: `lib/common.sh` (append)
- Test: `tests/common_detect.bats`

- [ ] **Step 1: Write the failing test**

`tests/common_detect.bats`:
```bash
setup() { TMP="$(mktemp -d)"; }
teardown() { rm -rf "$TMP"; }

@test "detect_brew_prefix uses brew when on PATH" {
  printf '#!/bin/sh\necho /opt/homebrew\n' > "$TMP/brew"; chmod +x "$TMP/brew"
  run bash -c "PATH='$TMP:$PATH'; . lib/common.sh; detect_brew_prefix"
  [ "$status" -eq 0 ]
  [ "$output" = "/opt/homebrew" ]
}

@test "detect_tmux dies when tmux missing under prefix" {
  printf '#!/bin/sh\necho %s\n' "$TMP" > "$TMP/brew"; chmod +x "$TMP/brew"
  run bash -c "PATH='$TMP:$PATH'; . lib/common.sh; detect_tmux 2>&1"
  [ "$status" -ne 0 ]
  [[ "$output" == *"tmux not found"* ]]
}

@test "detect_tmux returns path when present" {
  mkdir -p "$TMP/bin"; : > "$TMP/bin/tmux"; chmod +x "$TMP/bin/tmux"
  printf '#!/bin/sh\necho %s\n' "$TMP" > "$TMP/brew"; chmod +x "$TMP/brew"
  run bash -c "PATH='$TMP:$PATH'; . lib/common.sh; detect_tmux"
  [ "$status" -eq 0 ]
  [ "$output" = "$TMP/bin/tmux" ]
}
```

- [ ] **Step 2: Run test, verify it fails**

Run: `bats tests/common_detect.bats`
Expected: FAIL (`detect_brew_prefix` not defined).

- [ ] **Step 3: Write minimal implementation** (append to `lib/common.sh`)

```bash
detect_brew_prefix() {
  if command -v brew >/dev/null 2>&1; then brew --prefix
  elif [ -x /opt/homebrew/bin/brew ]; then echo /opt/homebrew
  elif [ -x /usr/local/bin/brew ]; then echo /usr/local
  else die "Homebrew not found (install from https://brew.sh)"; fi
}
detect_tmux() {
  local p; p="$(detect_brew_prefix)/bin/tmux"
  [ -x "$p" ] || die "tmux not found at $p (run: brew install tmux)"
  printf '%s\n' "$p"
}
```

- [ ] **Step 4: Run test, verify it passes**

Run: `bats tests/common_detect.bats`
Expected: 3 tests PASS.

- [ ] **Step 5: Commit**

```bash
git add lib/common.sh tests/common_detect.bats
git commit -m "feat: detect_brew_prefix/detect_tmux (Intel+ARM, TDD)"
```

---

## Task 6: `lib/common.sh` — `render_template`

**Files:**
- Modify: `lib/common.sh` (append)
- Test: `tests/common_render.bats`

- [ ] **Step 1: Write the failing test**

`tests/common_render.bats`:
```bash
setup() { TMP="$(mktemp -d)"; }
teardown() { rm -rf "$TMP"; }

@test "render_template substitutes all placeholders" {
  printf 'tmux=%s home=%s label=%s s=%s i=%s\n' '{{TMUX}}' '{{HOME}}' '{{LABEL}}' '{{SESSION}}' '{{INTERVAL}}' > "$TMP/t.tmpl"
  run bash -c ". lib/common.sh; TPL_TMUX=/x/tmux TPL_HOME=/Users/y TPL_LABEL=com.y.z TPL_SESSION=sess TPL_INTERVAL=60 render_template '$TMP/t.tmpl' '$TMP/out'; cat '$TMP/out'"
  [ "$status" -eq 0 ]
  [ "$output" = "tmux=/x/tmux home=/Users/y label=com.y.z s=sess i=60" ]
}

@test "render_template leaves no {{ }} markers" {
  printf '{{HOME}}/{{SESSION}}' > "$TMP/t.tmpl"
  bash -c ". lib/common.sh; TPL_TMUX=a TPL_HOME=/h TPL_LABEL=l TPL_SESSION=s TPL_INTERVAL=1 render_template '$TMP/t.tmpl' '$TMP/o'"
  run grep -c '{{' "$TMP/o"
  [ "$output" = "0" ]
}
```

- [ ] **Step 2: Run test, verify it fails**

Run: `bats tests/common_render.bats`
Expected: FAIL (`render_template` not defined).

- [ ] **Step 3: Write minimal implementation** (append to `lib/common.sh`)

```bash
# render_template <tmpl> <out>  (uses TPL_TMUX/TPL_HOME/TPL_LABEL/TPL_SESSION/TPL_INTERVAL)
render_template() {
  local tmpl="$1" out="$2"
  sed \
    -e "s|{{TMUX}}|${TPL_TMUX}|g" \
    -e "s|{{HOME}}|${TPL_HOME}|g" \
    -e "s|{{LABEL}}|${TPL_LABEL}|g" \
    -e "s|{{SESSION}}|${TPL_SESSION}|g" \
    -e "s|{{INTERVAL}}|${TPL_INTERVAL}|g" \
    "$tmpl" > "$out"
}
```

- [ ] **Step 4: Run test, verify it passes**

Run: `bats tests/common_render.bats`
Expected: 2 tests PASS.

- [ ] **Step 5: Commit**

```bash
git add lib/common.sh tests/common_render.bats
git commit -m "feat: render_template (TDD)"
```

---

## Task 7: Templates

**Files:**
- Create: `templates/start.sh.tmpl`, `templates/plist.tmpl`, `templates/CLAUDE.md.tmpl`
- Test: `tests/templates_render.bats`

- [ ] **Step 1: Write the failing test**

`tests/templates_render.bats`:
```bash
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
```

- [ ] **Step 2: Run test, verify it fails**

Run: `bats tests/templates_render.bats`
Expected: FAIL (templates absent).

- [ ] **Step 3: Create `templates/start.sh.tmpl`**

```zsh
#!/bin/zsh
source ~/.zshrc

if {{TMUX}} has-session -t {{SESSION}} 2>/dev/null; then
  exit 0
fi

{{TMUX}} new-session -d -s {{SESSION}} \
  'cd ~ && source ~/.zshrc && claude --channels plugin:telegram@claude-plugins-official --dangerously-skip-permissions'
```

- [ ] **Step 4: Create `templates/plist.tmpl`**

```xml
<?xml version="1.0" encoding="UTF-8"?>
<!DOCTYPE plist PUBLIC "-//Apple//DTD PLIST 1.0//EN" "http://www.apple.com/DTDs/PropertyList-1.0.dtd">
<plist version="1.0">
<dict>
    <key>Label</key>
    <string>{{LABEL}}</string>
    <key>ProgramArguments</key>
    <array>
        <string>/bin/zsh</string>
        <string>{{HOME}}/bin/{{SESSION}}.sh</string>
    </array>
    <key>RunAtLoad</key>
    <true/>
    <key>StartInterval</key>
    <integer>{{INTERVAL}}</integer>
    <key>StandardOutPath</key>
    <string>/tmp/{{SESSION}}.log</string>
    <key>StandardErrorPath</key>
    <string>/tmp/{{SESSION}}.log</string>
</dict>
</plist>
```

- [ ] **Step 5: Create `templates/CLAUDE.md.tmpl`**

```markdown
# {{SESSION}} — Auto-started Claude Code (Telegram channel)

This session is auto-started by LaunchAgent `{{LABEL}}` →
`{{HOME}}/bin/{{SESSION}}.sh` → tmux session `{{SESSION}}` running:

`claude --channels plugin:telegram@claude-plugins-official --dangerously-skip-permissions`

Role: receive Telegram channel messages and act on them with bypass permissions.
Watchdog: launchd `StartInterval` re-runs the idempotent start script, so a
dead session self-heals within the interval. Workspace trust is pre-accepted
in `~/.claude.json`; channel/dangerous-mode prompts are skipped via
`~/.claude/settings.json`.
```

- [ ] **Step 6: Run test, verify it passes**

Run: `bats tests/templates_render.bats`
Expected: 2 tests PASS.

- [ ] **Step 7: Commit**

```bash
git add templates tests/templates_render.bats
git commit -m "feat: start/plist/CLAUDE.md templates (TDD)"
```

---

## Task 8: `lib/steps.sh` — config-driven settings/trust steps

**Files:**
- Create: `lib/steps.sh`
- Test: `tests/steps_config.bats`

These steps mutate JSON files. They are testable by pointing `CLAUDE_JSON`/`SETTINGS_JSON` env overrides at temp fixtures.

- [ ] **Step 1: Write the failing test**

`tests/steps_config.bats`:
```bash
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
```

- [ ] **Step 2: Run test, verify it fails**

Run: `bats tests/steps_config.bats`
Expected: FAIL (`lib/steps.sh` absent).

- [ ] **Step 3: Write minimal implementation** — `lib/steps.sh` (config steps only)

```bash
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
  for p in "${PLUGINS[@]}"; do ep="$(python3 -c 'import json,sys;d=json.loads(sys.argv[1]);d[sys.argv[2]]=True;print(json.dumps(d))' "$ep" "$p")"; done
  json_merge "$SETTINGS_JSON" '["enabledPlugins"]' "$ep"
  json_merge "$SETTINGS_JSON" '["extraKnownMarketplaces"]' "${EXTRA_MARKETPLACES_JSON:-{}}"
  log "settings.json patched"
}

step_trust() {
  [ -f "$CLAUDE_JSON" ] || echo '{}' > "$CLAUDE_JSON"
  backup_once "$CLAUDE_JSON" >/dev/null
  json_set "$CLAUDE_JSON" "[\"projects\",\"${TPL_HOME:-$HOME}\",\"hasTrustDialogAccepted\"]" 'true'
  json_set "$CLAUDE_JSON" "[\"projects\",\"${TPL_HOME:-$HOME}\",\"hasCompletedProjectOnboarding\"]" 'true'
  log "workspace trust pre-accepted for ${TPL_HOME:-$HOME}"
}
```

- [ ] **Step 4: Run test, verify it passes**

Run: `bats tests/steps_config.bats`
Expected: 2 tests PASS.

- [ ] **Step 5: Commit**

```bash
git add lib/steps.sh tests/steps_config.bats
git commit -m "feat: step_settings/step_trust idempotent JSON steps (TDD)"
```

---

## Task 9: `lib/steps.sh` — LaunchAgent + side-effectful steps

**Files:**
- Modify: `lib/steps.sh` (append)
- Test: `tests/steps_guards.bats`

Side-effectful steps (`launchctl`, plugin install, bun, npx, chromium) honor a `DRY_RUN` flag and use idempotency guard predicates. Only the guard predicates are unit-tested; the side effects are exercised in the Task 14 integration test on the real (already-provisioned) machine.

- [ ] **Step 1: Write the failing test** — `tests/steps_guards.bats`

```bash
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
```

- [ ] **Step 2: Run test, verify it fails**

Run: `bats tests/steps_guards.bats`
Expected: FAIL (predicates/`step_launchagent` not defined).

- [ ] **Step 3: Write minimal implementation** (append to `lib/steps.sh`)

```bash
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
    if printf '%s\n' "$have" | grep -q "${p%@*}@"; then log "plugin present: $p";
    else run_cmd claude plugin install "$p" --scope user; fi
  done
}

step_bun() {
  if ! command -v bun >/dev/null 2>&1; then
    run_cmd bash -c 'curl -fsSL https://bun.sh/install | bash'
  fi
  local d; d="$(compgen -G "$HOME/.claude/plugins/cache/claude-plugins-official/telegram/*" 2>/dev/null | tail -1)"
  [ -n "$d" ] && run_cmd bash -c "cd '$d' && bun install" || warn "telegram plugin dir not found yet (re-run after step_plugins)"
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
  log "~/CLAUDE.md written"
}
```

- [ ] **Step 4: Run test, verify it passes**

Run: `bats tests/steps_guards.bats`
Expected: 3 tests PASS.

- [ ] **Step 5: shellcheck**

Run: `shellcheck -x lib/common.sh lib/steps.sh`
Expected: no errors (warnings about sourced files acceptable; fix any error-level findings).

- [ ] **Step 6: Commit**

```bash
git add lib/steps.sh tests/steps_guards.bats
git commit -m "feat: launchagent + side-effectful steps with guards/dry-run (TDD)"
```

---

## Task 10: `lib/verify.sh` — PASS/FAIL gate

**Files:**
- Create: `lib/verify.sh`
- Test: `tests/verify.bats`

- [ ] **Step 1: Write the failing test** — `tests/verify.bats`

```bash
setup() { TMP="$(mktemp -d)"; }
teardown() { rm -rf "$TMP"; }

@test "verify_one reports PASS/FAIL and accumulates failures" {
  run bash -c '. lib/common.sh; . lib/verify.sh; verify_one "ok check" true; verify_one "bad check" false; echo "rc=$VERIFY_FAILS"'
  [[ "$output" == *"PASS"*"ok check"* ]]
  [[ "$output" == *"FAIL"*"bad check"* ]]
  [[ "$output" == *"rc=1"* ]]
}

@test "verify_all exits non-zero when a check fails" {
  run bash -c '. lib/common.sh; . lib/verify.sh; VERIFY_FAILS=2; verify_summary'
  [ "$status" -ne 0 ]
}
```

- [ ] **Step 2: Run test, verify it fails**

Run: `bats tests/verify.bats`
Expected: FAIL (`lib/verify.sh` absent).

- [ ] **Step 3: Write minimal implementation** — `lib/verify.sh`

```bash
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
```

- [ ] **Step 4: Run test, verify it passes**

Run: `bats tests/verify.bats`
Expected: 2 tests PASS.

- [ ] **Step 5: Commit**

```bash
git add lib/verify.sh tests/verify.bats
git commit -m "feat: verify.sh PASS/FAIL gate (TDD)"
```

---

## Task 11: `install.sh` orchestrator

**Files:**
- Create: `install.sh`
- Test: `tests/install_cli.bats`

- [ ] **Step 1: Write the failing test** — `tests/install_cli.bats`

```bash
@test "install.sh --help exits 0 and lists flags" {
  run bash install.sh --help
  [ "$status" -eq 0 ]
  [[ "$output" == *"--dry-run"* ]]
  [[ "$output" == *"--check"* ]]
}

@test "install.sh --dry-run runs steps without mutating system" {
  run bash install.sh --dry-run
  [ "$status" -eq 0 ]
  [[ "$output" == *"DRY"* ]]
}
```

- [ ] **Step 2: Run test, verify it fails**

Run: `bats tests/install_cli.bats`
Expected: FAIL (`install.sh` absent).

- [ ] **Step 3: Write minimal implementation** — `install.sh`

```bash
#!/usr/bin/env bash
set -euo pipefail
ROOT="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
export ROOT
. "$ROOT/lib/common.sh"
. "$ROOT/lib/steps.sh"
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
[ -f "$ROOT/config.sh" ] && . "$ROOT/config.sh" || . "$ROOT/config.example.sh"
export TPL_USER="$(id -un)"
export TPL_HOME="$HOME"
export TPL_TMUX="$(detect_tmux)"
export TPL_SESSION="$SESSION_NAME"
export TPL_LABEL="${LABEL:-com.${TPL_USER}.${SESSION_NAME}}"
export TPL_INTERVAL="$WATCHDOG_INTERVAL"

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
```

- [ ] **Step 4: Add `step_token` + `print_manual_checklist` to `lib/steps.sh`**

Append to `lib/steps.sh`:
```bash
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
```

- [ ] **Step 5: Run test, verify it passes**

Run: `bats tests/install_cli.bats`
Expected: 2 tests PASS.

- [ ] **Step 6: shellcheck gate**

Run: `shellcheck -x install.sh lib/common.sh lib/steps.sh lib/verify.sh`
Expected: zero error-level findings.

- [ ] **Step 7: Commit**

```bash
git add install.sh lib/steps.sh tests/install_cli.bats
git commit -m "feat: install.sh orchestrator + token/checklist (TDD)"
```

---

## Task 12: `uninstall.sh`

**Files:**
- Create: `uninstall.sh`
- Test: `tests/uninstall.bats`

- [ ] **Step 1: Write the failing test** — `tests/uninstall.bats`

```bash
setup() { TMP="$(mktemp -d)"; }
teardown() { rm -rf "$TMP"; }

@test "restore_latest_backup restores newest .bak-* over target" {
  printf 'new' > "$TMP/f"
  printf 'old' > "$TMP/f.bak-20260101-000000"
  run bash -c ". lib/common.sh; . uninstall.sh --lib-only; restore_latest_backup '$TMP/f'"
  [ "$status" -eq 0 ]
  [ "$(cat "$TMP/f")" = old ]
}

@test "restore_latest_backup no-op when no backup" {
  printf 'x' > "$TMP/f"
  run bash -c ". lib/common.sh; . uninstall.sh --lib-only; restore_latest_backup '$TMP/f'"
  [ "$status" -eq 0 ]
  [ "$(cat "$TMP/f")" = x ]
}
```

- [ ] **Step 2: Run test, verify it fails**

Run: `bats tests/uninstall.bats`
Expected: FAIL (`uninstall.sh` absent).

- [ ] **Step 3: Write minimal implementation** — `uninstall.sh`

```bash
#!/usr/bin/env bash
set -euo pipefail
ROOT="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
. "$ROOT/lib/common.sh"

restore_latest_backup() {
  local f="$1" b
  b="$(compgen -G "${f}.bak-*" 2>/dev/null | sort | tail -1 || true)"
  [ -n "$b" ] || return 0
  cp "$b" "$f"; log "restored $f from $(basename "$b")"
}

# Allow sourcing for tests without executing main
[ "${1:-}" = "--lib-only" ] && return 0 2>/dev/null || true

main() {
  local purge=0; [ "${1:-}" = "--purge" ] && purge=1
  [ -f "$ROOT/config.sh" ] && . "$ROOT/config.sh" || . "$ROOT/config.example.sh"
  local user; user="$(id -un)"
  local label="${LABEL:-com.${user}.${SESSION_NAME}}"
  launchctl bootout "gui/$(id -u)/$label" 2>/dev/null || true
  local tmux; tmux="$(detect_tmux)"
  "$tmux" kill-session -t "$SESSION_NAME" 2>/dev/null || true
  restore_latest_backup "$HOME/.claude/settings.json"
  restore_latest_backup "$HOME/.claude.json"
  restore_latest_backup "$HOME/Library/LaunchAgents/$label.plist"
  if [ "$purge" = 1 ]; then
    rm -f "$HOME/bin/$SESSION_NAME.sh" "$HOME/Library/LaunchAgents/$label.plist"
    log "purged start script + plist"
  fi
  log "uninstall done (plugins/caches preserved${purge:+; purged local files})"
}
main "$@"
```

- [ ] **Step 4: Run test, verify it passes**

Run: `bats tests/uninstall.bats`
Expected: 2 tests PASS.

- [ ] **Step 5: shellcheck + commit**

```bash
shellcheck -x uninstall.sh
git add uninstall.sh tests/uninstall.bats
git commit -m "feat: uninstall.sh with backup restore (TDD)"
```

---

## Task 13: README

**Files:**
- Create: `README.md`

- [ ] **Step 1: Write `README.md`**

````markdown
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
````

- [ ] **Step 2: Commit**

```bash
git add README.md
git commit -m "docs: README (install, manual steps, rollback, troubleshooting)"
```

---

## Task 14: Idempotency integration test (this MacBook)

**Goal:** This MacBook is already provisioned. A correct idempotent installer must re-run as a safe no-op and `--check` must PASS — this is the real-world validation since Mac mini is out of scope.

**Files:** none (validation only)

- [ ] **Step 1: Snapshot critical files**

Run:
```bash
cp ~/.claude.json /tmp/claudejson.pre
cp ~/.claude/settings.json /tmp/settings.pre
md5 -q ~/.claude.json ~/.claude/settings.json
```
Expected: two md5 hashes printed; files copied.

- [ ] **Step 2: Dry-run shows no destructive intent**

Run: `cd /Users/nowonjae/Desktop/claude-tg-bootstrap && ./install.sh --dry-run 2>&1 | tail -20`
Expected: only `DRY:`/`present`/`patched` lines; no errors.

- [ ] **Step 3: Real idempotent re-run**

Run: `./install.sh --yes 2>&1 | tail -25`
Expected: steps report "present"/"cached"/"patched"; no plugin re-downloads; exits 0; verification block prints.

- [ ] **Step 4: Verify the existing bot was not disrupted**

Run:
```bash
$(./install.sh --check 2>&1 | grep -q 'all checks PASS' && echo OK || echo CHECK-FAIL)
tmux has-session -t claude-tg && echo "bot alive"
python3 -c "import json;print(json.load(open('/tmp/claudejson.pre'))['projects']['/Users/nowonjae']['hasTrustDialogAccepted'])"
python3 -c "import json;print(json.load(open(open('/dev/stdin').readline().strip())))" <<<"$HOME/.claude.json" 2>/dev/null || python3 -c "import json;print(json.load(open('$HOME/.claude.json'))['projects']['$HOME']['hasTrustDialogAccepted'])"
```
Expected: `all checks PASS`, `bot alive`, trust flag `True` before and after (no regression).

- [ ] **Step 5: Confirm no unintended diff to claude.json keys**

Run:
```bash
python3 - <<'PY'
import json
a=json.load(open('/tmp/claudejson.pre')); b=json.load(open(f"{__import__('os').environ['HOME']}/.claude.json"))
pa=a['projects']['/Users/nowonjae']; pb=b['projects']['/Users/nowonjae']
print('trust pre/post:', pa.get('hasTrustDialogAccepted'), pb.get('hasTrustDialogAccepted'))
print('onboarding pre/post:', pa.get('hasCompletedProjectOnboarding'), pb.get('hasCompletedProjectOnboarding'))
print('top-level key count pre/post:', len(a), len(b))
PY
```
Expected: trust `True True`, onboarding `True True`, key count unchanged (idempotent patch added nothing new).

- [ ] **Step 6: Full test suite + shellcheck**

Run:
```bash
bats tests/ && shellcheck -x install.sh uninstall.sh lib/*.sh
```
Expected: all bats PASS; shellcheck zero error-level findings.

- [ ] **Step 7: Commit validation note**

```bash
git commit --allow-empty -m "test: idempotency validated on provisioned MacBook (re-run no-op, --check PASS, bot undisturbed)"
```

---

## Task 15: Wrap-up

- [ ] **Step 1: Final tree review**

Run: `cd /Users/nowonjae/Desktop/claude-tg-bootstrap && git ls-files && git log --oneline`
Expected: all files tracked; clean history of TDD commits.

- [ ] **Step 2: Push decision**

Do **not** push automatically. Report to the user that the repo is complete and local, and ask whether to create the public GitHub repo `skybaer0804/claude-tg-bootstrap` and push (the user controls outward-facing publish; `gh repo create` only on explicit instruction).

- [ ] **Step 3: Hand off Track B**

Note that the nova-skills `agent-telegram` thin-skill rewrite is a separate plan governed by nova-skills CLAUDE.md RED-GREEN-REFACTOR skill-TDD; offer to brainstorm/plan Track B next.

---

## Self-Review

**Spec coverage** (spec §→task):
- §3 repo structure → Tasks 1,7; lib split → Tasks 2-10
- §4.1 autodetect → Task 5, Task 11 Step 3
- §4.2 LaunchAgent watchdog (`bootstrap`, `StartInterval`) → Tasks 7,9
- §4.3 settings.json patch → Task 8
- §4.4 claude.json trust → Task 8
- §4.5 plugins → Task 9 (`step_plugins`)
- §4.6 Bun → Task 9 (`step_bun`)
- §4.7 npx warm (perl-alarm bound, present-check skip) → Task 9 (`step_npx_warm`)
- §4.8 Chromium shared cache, no `PLAYWRIGHT_BROWSERS_PATH=0`, INSTALLATION_COMPLETE skip → Task 9 (`step_chromium`)
- §4.9 ~/CLAUDE.md → Tasks 7,9 (`step_claudemd`)
- §5 manual steps (token/pairing/login) → Task 11 (`step_token`, `print_manual_checklist`)
- §6 verify + rollback → Tasks 10,12
- §7 thin-skill rewrite → explicitly deferred to Track B (separate plan) — noted Tasks 1/15
- §9 risks: claude.json race → Task 14 Step 5 idempotency proof; Intel/ARM → Task 5; mcp revision drift → `chromium_present` is revision-agnostic glob (Task 9)

**Placeholder scan:** No TBD/TODO; every code step contains complete code; commands have expected output. ✓

**Type/name consistency:** `TPL_*` env names consistent across `render_template` (Task 6), templates (Task 7), steps (Tasks 8-9), install.sh (Task 11), verify.sh (Task 10). `json_set`/`json_merge` array-keys signature consistent (Tasks 4,8). `npx_pkg_present`/`chromium_present`/`run_cmd`/`DRY_RUN` consistent (Tasks 9,11). `restore_latest_backup` consistent (Task 12). ✓

**Gap note:** Spec §7 (skill rewrite) intentionally not a task here — scoped out as Track B per writing-plans "separate plan per independent subsystem"; recorded in Task 15 Step 3.

# shellcheck shell=bash
log()  { printf '\033[1;34m[bootstrap]\033[0m %s\n' "$*" >&2; }
warn() { printf '\033[1;33m[warn]\033[0m %s\n' "$*" >&2; }
die()  { printf '\033[1;31m[fail]\033[0m %s\n'  "$*" >&2; exit 1; }
need() { command -v "$1" >/dev/null 2>&1 || die "required command not found: $1"; }

BACKUP_STAMP="${BACKUP_STAMP:-$(date +%Y%m%d-%H%M%S)}"
backup_once() {
  local f="$1" b
  [ -f "$f" ] || return 0
  b="${f}.bak-${BACKUP_STAMP}"
  [ -f "$b" ] || cp "$f" "$b" || return 1
  printf '%s\n' "$b"
}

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
try:
    os.chmod(tmp, os.stat(file).st_mode & 0o777)
except FileNotFoundError:
    pass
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
try:
    os.chmod(tmp, os.stat(file).st_mode & 0o777)
except FileNotFoundError:
    pass
os.replace(tmp, file)
PY
}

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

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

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

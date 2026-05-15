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

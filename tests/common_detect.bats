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

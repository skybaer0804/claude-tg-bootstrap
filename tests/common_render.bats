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

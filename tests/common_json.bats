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

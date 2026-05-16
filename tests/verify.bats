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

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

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

#!/usr/bin/env bats

load helpers/test_helper

setup() {
    mm_test_setup
}

@test "version prints semantic version" {
    run "$MM_BIN" version
    [ "$status" -eq 0 ]
    [[ "$output" == "mm $MM_TEST_VERSION" ]]
}

@test "version mentions cached remote update without networking" {
    mkdir -p "$HOME/Library/Caches/mm"
    printf 'version=99.0.0\nchecked_at=1\n' > "$HOME/Library/Caches/mm/remote-version"
    run "$MM_BIN" version
    [ "$status" -eq 0 ]
    [[ "$output" == *"mm $MM_TEST_VERSION"* ]]
    [[ "$output" == *"update available: 99.0.0"* ]]
}

@test "unknown command returns usage error" {
    run "$MM_BIN" does-not-exist
    [ "$status" -eq 64 ]
    [[ "$output" == *"Unknown command"* ]]
}

@test "help exits successfully" {
    run "$MM_BIN" help
    [ "$status" -eq 0 ]
    [[ "$output" == *"status"* ]]
}

@test "default command is status" {
    touch "$MM_MOCK_LOADED_DIR/io.mm.daily"
    run "$MM_BIN"
    [ "$status" -eq 0 ]
    [[ "$output" == *"MM $MM_TEST_VERSION"* ]]
    [[ "$output" == *"STATUS"* ]]
}

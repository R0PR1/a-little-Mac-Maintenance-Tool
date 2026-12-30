#!/usr/bin/env bats

load helpers/test_helper

setup() {
    mm_test_setup
}

@test "menubar status is disabled off macOS" {
    if [[ "$(uname -s)" == 'Darwin' ]]; then
        skip 'macOS runner'
    fi
    run "$MM_BIN" menubar status
    [ "$status" -eq 0 ]
    [[ "$output" == *"macOS only"* || "$output" == *"disabled"* ]]
}

@test "menubar enable is refused off macOS" {
    if [[ "$(uname -s)" == 'Darwin' ]]; then
        skip 'macOS runner'
    fi
    run "$MM_BIN" menubar enable
    [ "$status" -eq 2 ]
    [[ "$output" == *"macOS only"* ]]
}

@test "menubar disable is refused off macOS" {
    if [[ "$(uname -s)" == 'Darwin' ]]; then
        skip 'macOS runner'
    fi
    run "$MM_BIN" menubar disable
    [ "$status" -eq 2 ]
    [[ "$output" == *"macOS only"* ]]
}

@test "menubar unknown subcommand is a usage error" {
    run "$MM_BIN" menubar nope
    [ "$status" -eq 64 ]
}

@test "help lists menubar" {
    run "$MM_BIN" help
    [ "$status" -eq 0 ]
    [[ "$output" == *"menubar"* ]]
}

@test "menubar status is disabled before enable" {
    [[ "$(uname -s)" == 'Darwin' ]] || skip 'Linux runner'
    run "$MM_BIN" menubar status
    [ "$status" -eq 0 ]
    [[ "$output" == *"disabled"* || "$output" == *"enabled"* || "$output" == *"not loaded"* ]]
}

@test "menubar user PATH includes Homebrew prefixes" {
    load_mm_libs
    # shellcheck source=/dev/null
    source "$BATS_TEST_DIRNAME/../lib/mm/menubar.sh"
    run mm_user_path
    [ "$status" -eq 0 ]
    [[ "$output" == "$HOME/.local/bin:"* ]]
    [[ "$output" == *"/opt/homebrew/bin"* ]]
    [[ "$output" == *"/usr/local/bin"* ]]
}

@test "menubar plist sets PATH and MM_BIN" {
    load_mm_libs
    # shellcheck source=/dev/null
    source "$BATS_TEST_DIRNAME/../lib/mm/menubar.sh"
    extra="$BATS_TEST_TMPDIR/fake-extra"
    printf '%s\n' '#!/bin/sh' > "$extra"
    chmod +x "$extra"
    mm_menubar_write_plist "$extra"
    plist="$(mm_menubar_plist_path)"
    [[ -f "$plist" ]]
    grep -q '<string>io.mm.menubar</string>' "$plist"
    grep -A1 '<key>PATH</key>' "$plist" | grep -q '/opt/homebrew/bin'
    grep -A1 '<key>PATH</key>' "$plist" | grep -q '.local/bin'
    grep -A1 '<key>MM_BIN</key>' "$plist" | grep -q 'mm'
}

@test "menubar plist sets MM_ROOT for docs" {
    load_mm_libs
    # shellcheck source=/dev/null
    source "$BATS_TEST_DIRNAME/../lib/mm/menubar.sh"
    extra="$BATS_TEST_TMPDIR/fake-extra"
    printf '%s\n' '#!/bin/sh' > "$extra"
    chmod +x "$extra"
    mm_menubar_write_plist "$extra"
    plist="$(mm_menubar_plist_path)"
    grep -A1 '<key>MM_ROOT</key>' "$plist" | grep -q '<string>'
}

@test "user guide docs ship in the tree" {
    [[ -f "$BATS_TEST_DIRNAME/../docs/user-guide.md" ]]
    [[ -f "$BATS_TEST_DIRNAME/../docs/user-guide.html" ]]
    grep -qi 'launchd' "$BATS_TEST_DIRNAME/../docs/user-guide.md"
}

@test "the built menu extra decodes the real status JSON" {
    extra="$BATS_TEST_DIRNAME/../macos/build/MmExtra.app/Contents/MacOS/mm-extra"
    [[ -x "$extra" ]] || skip 'menu extra not built'
    export MM_MOCK_FILEVAULT=off MM_MOCK_OUTDATED_FORMULAE=2 MM_MOCK_DISK_PCT=95
    touch "$MM_MOCK_LOADED_DIR/io.mm.daily"
    "$MM_BIN" status --json > "$BATS_TEST_TMPDIR/status.json" || true
    run "$extra" --problems "$BATS_TEST_TMPDIR/status.json"
    [ "$status" -eq 0 ]
    # Most serious first, and Homebrew counted once.
    [ "${lines[0]}" = 'error Disk' ]
    [ "${#lines[@]}" -eq 3 ]
    [[ "$output" == *"warn Homebrew"* ]]
    [[ "$output" == *"warn FileVault"* ]]
}

@test "the built menu extra carries the version from VERSION" {
    plist="$BATS_TEST_DIRNAME/../macos/build/MmExtra.app/Contents/Info.plist"
    [[ -f "$plist" ]] || skip 'menu extra not built'
    [ "$(grep -c "<string>$MM_TEST_VERSION</string>" "$plist")" -eq 2 ]
}

@test "the guide has the same sections in English and French" {
    guide="$BATS_TEST_DIRNAME/../docs/user-guide.html"
    english="$(sed -n '/<main lang="en">/,/<\/main>/p' "$guide" | grep -Ec '<(h2|tr|li|p)[ >]')"
    french="$(sed -n '/<main lang="fr">/,/<\/main>/p' "$guide" | grep -Ec '<(h2|tr|li|p)[ >]')"
    [ "$english" -gt 20 ]
    [ "$english" -eq "$french" ]
}

@test "local snapshot cleanup uses simulated disk readings and tmutil" {
    [[ "$(uname -s)" == 'Darwin' ]] || skip 'macOS only'
    swiftc -parse-as-library "$BATS_TEST_DIRNAME/../macos/LocalSnapshots.swift" \
        "$BATS_TEST_DIRNAME/LocalSnapshotsTests.swift" -o "$BATS_TEST_TMPDIR/check"
    "$BATS_TEST_TMPDIR/check" "$BATS_TEST_TMPDIR/lock"
}

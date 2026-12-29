#!/usr/bin/env bats

load helpers/test_helper

setup() {
    mm_test_setup
    touch "$MM_MOCK_LOADED_DIR/io.mm.daily"
    bin="$BATS_TEST_TMPDIR/bin"
    mkdir -p "$bin"
    cat > "$bin/claude" <<'EOF'
#!/usr/bin/env bash
printf 'claude %s\n' "$*" >> "$MM_MOCK_LOG"
cat > "$HOME/sent.txt"
printf '{"structured_output":{"answer":"Disk is fine.","actions":["mm storage","rm -rf /"]}}'
EOF
    chmod +x "$bin/claude"
    export MM_AGENTS_PATH="$bin:$BATS_TEST_DIRNAME/fixtures/bin:/usr/bin:/bin"
}

@test "nothing is sent to a cloud model without confirmation" {
    run "$MM_BIN" ask --with claude 'why?' < /dev/null
    [ "$status" -eq 2 ]
    [[ "$output" == *"will be sent to claude"* ]]
    [[ ! -e "$HOME/sent.txt" ]]
}

@test "a confirmed question runs without tools and drops unknown commands" {
    export MM_MOCK_OUTDATED_FORMULAE=2
    run "$MM_BIN" ask --with claude --yes 'why?'
    [ "$status" -eq 0 ]
    [[ "$output" == *"Disk is fine."* ]]
    [[ "$output" == *"→ mm storage"* ]]
    [[ "$output" != *"rm -rf"* ]]
    grep -q -- '--safe-mode --tools  ' "$MM_MOCK_LOG"
    grep -q 'PROBLEM Formulae: 2 outdated' "$HOME/sent.txt"
}

@test "facts carry no home path" {
    printf '1\nOllama|agent|14000000|%s/.ollama\n' "$HOME" > "$HOME/Library/Caches/mm/storage"
    run "$MM_BIN" ask --with claude --preview 'why?'
    [ "$status" -eq 0 ]
    [[ "$output" == *"Ollama: 13.4 GB"* ]]
    [[ "$output" != *"$HOME"* ]]
}

@test "ask validates its arguments" {
    run "$MM_BIN" ask
    [ "$status" -eq 64 ]
    run "$MM_BIN" ask --with evil 'why?'
    [ "$status" -eq 64 ]
}

@test "storage measures existing folders only and caches them" {
    mkdir -p "$HOME/.ollama"
    printf 'x' > "$HOME/.ollama/model"
    export MM_MOCK_BREW_PREFIX="$BATS_TEST_TMPDIR/none"
    run "$MM_BIN" storage
    [ "$status" -eq 0 ]
    [[ "$output" == *"Ollama"* ]]
    [[ "$output" != *"Hermes"* ]]
    grep -q '^Ollama|agent|' "$HOME/Library/Caches/mm/storage"
}

@test "a local question is answered with mm's own checks, never with model text" {
    export MM_MOCK_TM_BACKUP='2026-08-01 05:15:00' MM_MOCK_FILEVAULT=off
    export MM_EXTRA_BIN="$bin/extra"
    printf '#!/usr/bin/env bash\ncat >/dev/null\nprintf "Time Machine\\nSIP\\n"\n' > "$MM_EXTRA_BIN"
    chmod +x "$MM_EXTRA_BIN"
    run "$MM_BIN" ask 'Is my backup fine?'
    [ "$status" -eq 0 ]
    [ "${lines[0]}" = '! Time Machine      40d ago' ]
    [[ "${lines[1]}" == *"Connect the backup disk"* ]]
    [ "${lines[2]}" = '✓ SIP               enabled' ]
    [ "${#lines[@]}" -eq 3 ]
}

@test "explain lists problems and advice without any model" {
    export MM_MOCK_FILEVAULT=off MM_MOCK_DISK_PCT=95
    run "$MM_BIN" explain
    [ "$status" -eq 0 ]
    [[ "${lines[0]}" == '✗ Disk'* ]]
    [[ "$output" == *"! FileVault"*"Turn on FileVault"* ]]
    [[ "$output" != *"✓"* ]]
}

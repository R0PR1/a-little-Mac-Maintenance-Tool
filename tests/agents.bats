#!/usr/bin/env bats

load helpers/test_helper

fake_agent() {
    mkdir -p "$(dirname "$1")"
    printf '#!/usr/bin/env bash\nprintf "%%s\\n" "%s $*" >> "$MM_MOCK_LOG"\n%s\n' "$(basename "$1")" "$2" > "$1"
    chmod +x "$1"
}

setup() {
    mm_test_setup
    touch "$MM_MOCK_LOADED_DIR/io.mm.daily"
    root="$BATS_TEST_TMPDIR/opt"
    bin="$root/bin"
    mkdir -p "$bin"
    fake_agent "$root/Caskroom/claude-code@latest/2.1.300/claude" 'echo "2.1.300 (Claude Code)"'
    fake_agent "$root/Cellar/gemini-cli/0.73.0/bin/gemini" 'echo 0.73.0'
    fake_agent "$root/share/cursor-agent" 'echo 2026.12.23-045d656'
    ln -s "$root/Caskroom/claude-code@latest/2.1.300/claude" "$bin/claude"
    ln -s "$root/Cellar/gemini-cli/0.73.0/bin/gemini" "$bin/gemini"
    ln -s "$root/share/cursor-agent" "$bin/cursor-agent"
    printf '#!/usr/bin/env bash\nexit "${MM_MOCK_PGREP:-1}"\n' > "$bin/pgrep"
    chmod +x "$bin/pgrep"
    export MM_AGENTS_PATH="$bin:$BATS_TEST_DIRNAME/fixtures/bin:/usr/bin:/bin"
}

@test "agents reports outdated, unsupported and current agents" {
    run "$MM_BIN" agents
    [ "$status" -eq 1 ]
    [[ "$output" == *"! Claude Code"*"2.1.300 → 2.1.358 · Homebrew"* ]]
    [[ "$output" == *"! Gemini CLI"*"no longer supported"* ]]
    [[ "$output" == *"Replacement: brew install --cask antigravity-cli"* ]]
    [[ "$output" == *"✓ Cursor Agent"*"own updater"* ]]
    ! grep -q '^brew upgrade' "$MM_MOCK_LOG"
}

@test "Hermes announces its own updates" {
    fake_agent "$bin/hermes" 'echo "Hermes Agent v1.0.0 (2026.9.24)"; echo "Update available — run hermes update"'
    run "$MM_BIN" agents
    [[ "$output" == *"! Hermes"*"1.0.0 → newer version"* ]]
}

@test "agents are found outside the current PATH, and duplicates are named" {
    fake_agent "$BATS_TEST_TMPDIR/other/claude" 'echo 1.0.0'
    export MM_AGENTS_PATH="$MM_AGENTS_PATH:$BATS_TEST_TMPDIR/other"
    run "$MM_BIN" agents
    [[ "$output" == *"2 copies in PATH"* ]]
}

@test "agents update goes through the channel that installed the agent" {
    run "$MM_BIN" agents update claude
    grep -q '^brew upgrade --cask claude-code@latest' "$MM_MOCK_LOG"
    # The mock does not change the version, and mm must say so.
    [ "$status" -eq 1 ]
    [[ "$output" == *"still 2.1.300"* ]]
}

@test "a running agent is not updated unless forced" {
    export MM_MOCK_PGREP=0
    run "$MM_BIN" agents update --all
    [ "$status" -eq 1 ]
    [[ "$output" == *"Claude Code is running, skipped"* ]]
    ! grep -q '^brew upgrade' "$MM_MOCK_LOG"
    run "$MM_BIN" agents update claude --force
    grep -q '^brew upgrade --cask claude-code@latest' "$MM_MOCK_LOG"
}

@test "Hermes counts as running through its app or its gateway" {
    fake_agent "$bin/hermes" 'echo "Hermes Agent v1.0.0"; echo "Update available"'
    printf '#!/usr/bin/env bash\ngrep -Eq -- "${@: -1}" "$MM_MOCK_PS"\n' > "$bin/pgrep"
    export MM_MOCK_PS="$BATS_TEST_TMPDIR/ps"
    local process
    for process in '/x/Hermes.app/Contents/MacOS/Hermes' '/x/bin/python3 -m hermes_cli.main gateway run'; do
        printf '%s\n' "$process" > "$MM_MOCK_PS"
        run "$MM_BIN" agents update hermes
        [ "$status" -eq 1 ]
        [[ "$output" == *"Hermes is running, skipped"* ]]
    done
    ! grep -q '^hermes update' "$MM_MOCK_LOG"
    printf '/x/.hermes/node/bin/node server.cjs\n' > "$MM_MOCK_PS"
    run "$MM_BIN" agents update hermes
    grep -q '^hermes update --yes' "$MM_MOCK_LOG"
}

@test "an agent without an updater is not started to update it" {
    fake_agent "$bin/ollama" 'echo "ollama version is 0.1.0"'
    run "$MM_BIN" agents update ollama
    [ "$status" -eq 1 ]
    [[ "$output" == *"mm cannot update Ollama by itself"* ]]
    ! grep -q '^ollama $' "$MM_MOCK_LOG"
}

@test "agents fix installs the replacement, then removes the old agent" {
    run "$MM_BIN" agents fix gemini
    grep -q '^brew install --cask antigravity-cli$' "$MM_MOCK_LOG"
    fake_agent "$root/Caskroom/antigravity-cli/1.0/agy" 'echo 1.0.0'
    ln -s "$root/Caskroom/antigravity-cli/1.0/agy" "$bin/agy"
    run "$MM_BIN" agents fix gemini
    grep -q '^brew uninstall --formula gemini-cli$' "$MM_MOCK_LOG"
}

@test "an unsupported agent is never updated" {
    run "$MM_BIN" agents update gemini
    [ "$status" -eq 2 ]
    ! grep -q '^brew upgrade' "$MM_MOCK_LOG"
}

@test "the weekly job leaves agents alone unless opted in" {
    run "$MM_BIN" internal weekly
    ! grep -q '^brew upgrade' "$MM_MOCK_LOG"
    "$MM_BIN" config set weekly_agents true
    run "$MM_BIN" internal weekly
    grep -q '^brew upgrade --cask claude-code@latest' "$MM_MOCK_LOG"
}

@test "status reads the agent cache and runs no agent" {
    run "$MM_BIN" status
    [ "$status" -eq 0 ]
    [[ "$output" == *"not checked yet"* ]]
    "$MM_BIN" agents || true
    : > "$MM_MOCK_LOG"
    run "$MM_BIN" status --json
    [ "$status" -eq 1 ]
    ! grep -q '^claude' "$MM_MOCK_LOG"
    python3 -c '
import json,sys
d=json.load(sys.stdin)
a={i["id"]:i for i in d["agents"]["items"]}
assert a["claude"]["state"]=="outdated" and a["claude"]["latest"]=="2.1.358", a
assert a["gemini"]["replacement"]=="brew install --cask antigravity-cli", a
assert any(c["label"]=="AI agents" and c["detail"]=="1 outdated · 1 unsupported" for c in d["checks"])
' <<<"$output"
}

@test "security flags agents that skip approval or the sandbox" {
    mkdir -p "$HOME/.claude" "$HOME/.codex"
    printf '{"permissions":{"defaultMode":"bypassPermissions"}}' > "$HOME/.claude/settings.json"
    printf 'approval_policy = "never"\nsandbox_mode = "danger-full-access"\n[mcp_servers.a]\n[mcp_servers.a.env]\n' > "$HOME/.codex/config.toml"
    run "$MM_BIN" security
    [ "$status" -eq 1 ]
    [[ "$output" == *"! Claude access"*"without asking"* ]]
    [[ "$output" == *"! Codex access"*"sandbox disabled · never asks"* ]]
    printf '[profiles.x]\napproval_policy = "never"\n[mcp_servers.a]\n[mcp_servers.a.env]\n' > "$HOME/.codex/config.toml"
    run "$MM_BIN" security
    [[ "$output" == *"✓ Codex access"*"1 MCP servers"* ]]
}

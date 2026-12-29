#!/usr/bin/env bash

# label|kind|path. Folders macOS protects with a privacy prompt are left out.
mm_storage_catalog() {
    cat <<EOF_STORAGE
Ollama|agent|$HOME/.ollama
Hermes|agent|$HOME/.hermes
Codex|agent|${CODEX_HOME:-$HOME/.codex}
Claude Code|agent|$HOME/.claude
Cursor|agent|$HOME/.cursor
Cursor Agent|agent|$HOME/.local/share/cursor-agent
Gemini CLI|agent|$HOME/.gemini
LM Studio|agent|$HOME/.lmstudio
Homebrew|dev|$(mm_homebrew_prefix 2>/dev/null || printf '/opt/homebrew')
App caches|dev|$HOME/Library/Caches
Xcode tools|dev|$HOME/Library/Developer
Docker|dev|$HOME/.docker
Colima|dev|$HOME/.colima
npm|dev|$HOME/.npm
nvm|dev|$HOME/.nvm
Tool caches|dev|$HOME/.cache
Conda|dev|$HOME/anaconda3
Cargo|dev|$HOME/.cargo
Rust toolchains|dev|$HOME/.rustup
Go|dev|$HOME/go
Gradle|dev|$HOME/.gradle
Maven|dev|$HOME/.m2
EOF_STORAGE
}

mm_format_kb() {
    awk -v kb="$1" 'BEGIN {
        if (kb >= 1048576) printf "%.1f GB", kb / 1048576
        else printf "%d MB", kb / 1024
    }'
}

mm_storage_measure() {
    local label="$1" kind="$2" path="$3" kb
    # du exits 1 on unreadable subfolders but still prints the total.
    kb="$(mm_timeout 120 du -sk "$path" 2>/dev/null | awk 'END { print $1 }' || true)"
    [[ -z "$kb" ]] || printf '%s|%s|%s|%s\n' "$label" "$kind" "$kb" "$path"
}

mm_storage() {
    local label kind path kb rows dir started=0

    if [[ $# -gt 0 ]]; then
        mm_error 'Usage: mm storage'
        return 64
    fi

    mm_section 'STORAGE'
    mm_info 'Measuring agent and developer folders. mm never deletes anything.'
    dir="$(mktemp -d)"
    # Four at a time: enough to hide the slow ones without saturating the disk.
    while IFS='|' read -r label kind path; do
        [[ -d "$path" ]] || continue
        started=$((started + 1))
        mm_storage_measure "$label" "$kind" "$path" > "$dir/$started" &
        [[ $((started % 4)) -ne 0 ]] || wait
    done < <(mm_storage_catalog)
    wait
    rows="$(cat "$dir"/* 2>/dev/null | sort -t'|' -k3,3nr || true)"
    rm -rf "$dir"

    mkdir -p "$MM_CACHE_DIR"
    {
        mm_now
        [[ -z "$rows" ]] || printf '%s\n' "$rows"
    } > "$MM_STORAGE_CACHE.$$"
    mv "$MM_STORAGE_CACHE.$$" "$MM_STORAGE_CACHE"

    while IFS='|' read -r label kind kb path; do
        [[ -n "$label" ]] || continue
        mm_line_info "$label" "$(mm_format_kb "$kb")  $path"
    done <<<"$rows"
}

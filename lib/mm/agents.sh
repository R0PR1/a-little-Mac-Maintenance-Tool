#!/usr/bin/env bash

# AI coding agents: inventory, updates through the channel that installed them,
# and a read-only look at risky permission settings.

MM_AGENTS_TODO=0

# id|label|command|npm package|Homebrew reference|self-update arguments
# The Homebrew reference gives the latest version of agents installed elsewhere.
mm_agents_catalog() {
    cat <<'EOF_AGENTS'
claude|Claude Code|claude|@anthropic-ai/claude-code|cask:claude-code@latest|update
codex|Codex|codex|@openai/codex|cask:codex|update
gemini|Gemini CLI|gemini|@google/gemini-cli|formula:gemini-cli|
cursor|Cursor Agent|cursor-agent||cask:cursor-cli|update
agy|Antigravity|agy||cask:antigravity-cli|update
hermes|Hermes|hermes|||update --yes
ollama|Ollama|ollama||formula:ollama|
EOF_AGENTS
}

# ponytail: agents installed through nvm or another shell-only PATH are seen from
# a terminal, not from launchd. Read the login shell's PATH if that matters.
mm_agents_path() {
    printf '%s\n' "${MM_AGENTS_PATH:-$(mm_user_path):$PATH}"
}

mm_agent_channel() {
    local path="$1"
    local rest
    case "$path" in
        */Caskroom/*) rest="${path#*/Caskroom/}"; printf 'cask:%s\n' "${rest%%/*}" ;;
        */Cellar/*) rest="${path#*/Cellar/}"; printf 'formula:%s\n' "${rest%%/*}" ;;
        */node_modules/*) printf 'npm:\n' ;;
        *) printf 'self:\n' ;;
    esac
}

# ponytail: keeps the dotted number only, so two builds of one day look equal.
mm_agent_version() {
    grep -Eo '[0-9]+(\.[0-9]+)+' | head -n 1
}

# Prints "latest|unsupported|replacement" for one package of `brew info` output.
mm_agent_parse_info() {
    local info="$1"
    local name="$2"
    printf '%s\n' "$info" | awk -v name="$name" '
        /^==> / && ($2 == name || $2 == name ":") {
            inside = 1
            latest = $0
            sub(/^==> [^:]*: (stable )?/, "", latest)
            sub(/[ ,].*/, "", latest)
            next
        }
        /^==> [^ ]+( \(.*\))?: / { inside = 0 }
        inside && /^(Disabled|Deprecated) because/ { unsupported = 1 }
        inside && want { sub(/^ +/, ""); replacement = $0; want = 0 }
        inside && /^Replacement:/ { want = 1 }
        END { printf "%s|%s|%s\n", latest, unsupported, replacement }
    '
}

# Slow probes for one agent, written to files so that agents run in parallel.
mm_agent_probe() {
    local id="$1" path="$2" channel="$3" package="$4" dir="$5"
    if [[ "$channel" == 'npm:' ]]; then
        mm_timeout 20 npm view "$package" version </dev/null 2>/dev/null | mm_agent_version > "$dir/$id.latest" &
    fi
    mm_timeout 20 "$path" --version </dev/null > "$dir/$id.version" 2>/dev/null
    wait
}

mm_agents_scan() {
    local id label command package reference updater
    local path resolved version channel kind name copies latest unsupported replacement state
    local found='' casks='' formulae='' cask_info='' formula_info='' info dir
    local search_path
    search_path="$(mm_agents_path)"
    local PATH="$search_path"

    dir="$(mktemp -d)"
    while IFS='|' read -r id label command package reference updater; do
        path="$(command -v "$command" 2>/dev/null)" || continue
        resolved="$(readlink -f "$path" 2>/dev/null || printf '%s' "$path")"
        channel="$(mm_agent_channel "$resolved")"
        mm_agent_probe "$id" "$path" "$channel" "$package" "$dir" &
        copies="$(type -aP "$command" | while IFS= read -r path; do readlink -f "$path"; done | sort -u | wc -l | tr -d ' ')"
        [[ "$channel" == cask:* || "$channel" == formula:* ]] && reference="$channel"
        case "$reference" in
            cask:*) casks+=" ${reference#*:}" ;;
            formula:*) formulae+=" ${reference#*:}" ;;
        esac
        found+="$id|$label|$channel|$package|$reference|$path|$copies"$'\n'
    done < <(mm_agents_catalog)

    if mm_brew_present; then
        # Package names never contain spaces, so splitting them is intended.
        # shellcheck disable=SC2086
        [[ -z "$casks" ]] || cask_info="$(mm_brew info --cask $casks 2>/dev/null || true)"
        # shellcheck disable=SC2086
        [[ -z "$formulae" ]] || formula_info="$(mm_brew info --formula $formulae 2>/dev/null || true)"
    fi

    wait

    mkdir -p "$MM_CACHE_DIR"
    {
        mm_now
        while IFS='|' read -r id label channel package reference path copies; do
            [[ -n "$id" ]] || continue
            kind="${channel%%:*}"
            name="${channel#*:}"
            info="$cask_info"
            [[ "$reference" == formula:* ]] && info="$formula_info"
            IFS='|' read -r latest unsupported replacement \
                < <(mm_agent_parse_info "$info" "${reference#*:}")

            version="$(mm_agent_version < "$dir/$id.version" || true)"
            [[ ! -f "$dir/$id.latest" ]] || latest="$(cat "$dir/$id.latest")"
            [[ "$kind" != 'npm' ]] || name="$package"

            state='unknown'
            if [[ -n "$unsupported" ]]; then
                state='unsupported'
            elif [[ -n "$version" && -n "$latest" ]]; then
                state='ok'
                latest="$(printf '%s\n' "$latest" | mm_agent_version || true)"
                [[ "$(mm_version_compare "$version" "$latest")" == '-1' ]] && state='outdated'
            elif grep -qi 'update available' "$dir/$id.version"; then
                # Hermes reports this itself, without naming the new version.
                state='outdated'
            elif grep -qi 'up to date' "$dir/$id.version"; then
                state='ok'
            fi
            # Say so when the replacement Homebrew suggests is already here.
            if [[ -n "$replacement" && "$found" == *"|cask:${replacement##* }|"* ]]; then
                replacement="$(printf '%s' "$found" | grep -F "|cask:${replacement##* }|" | head -n 1 | cut -d'|' -f2), already installed"
            fi
            printf '%s|%s|%s|%s|%s|%s|%s|%s|%s|%s\n' "$id" "$label" "$version" "$latest" \
                "$kind" "$name" "$state" "$path" "$copies" "$replacement"
        done <<<"$found"
    } > "$MM_AGENTS_CACHE.$$"
    mv "$MM_AGENTS_CACHE.$$" "$MM_AGENTS_CACHE"
    rm -rf "$dir"
}

mm_agent_channel_name() {
    case "$1" in
        cask|formula) printf 'Homebrew' ;;
        npm) printf 'npm' ;;
        *) printf 'own updater' ;;
    esac
}

mm_agents_show() {
    local id label version latest channel package state path copies replacement via
    MM_EXIT_STATE=0

    mm_section 'AI AGENTS'
    mm_agents_scan
    while IFS='|' read -r id label version latest channel package state path copies replacement; do
        via="$(mm_agent_channel_name "$channel")"
        case "$state" in
            ok)
                mm_line_ok "$label" "$version · $via"
                ;;
            outdated)
                mm_line_warn "$label" "$version → ${latest:-newer version} · $via"
                mm_hint "mm agents update $id"
                mm_raise_state 1
                ;;
            unsupported)
                mm_line_warn "$label" "$version · no longer supported"
                [[ -z "$replacement" ]] || mm_hint "Replacement: $replacement"
                mm_raise_state 1
                ;;
            *)
                mm_line_info "$label" "${version:-unknown version} · latest version unknown · $via"
                ;;
        esac
        if [[ "$copies" -gt 1 ]]; then
            mm_hint "$copies copies in PATH; $path is the one used"
        fi
    done < <(tail -n +2 "$MM_AGENTS_CACHE")

    if [[ "$(wc -l < "$MM_AGENTS_CACHE")" -lt 2 ]]; then
        mm_info 'No AI agent found.'
    fi
    return "$MM_EXIT_STATE"
}

mm_agents_status_line() {
    local outdated unsupported total detail
    MM_AGENTS_TODO=0
    if [[ ! -s "$MM_AGENTS_CACHE" ]]; then
        mm_line_disabled 'AI agents' 'not checked yet'
        return 0
    fi
    total="$(awk -F'|' 'NR > 1 { n++ } END { print n + 0 }' "$MM_AGENTS_CACHE")"
    outdated="$(awk -F'|' 'NR > 1 && $7 == "outdated" { n++ } END { print n + 0 }' "$MM_AGENTS_CACHE")"
    unsupported="$(awk -F'|' 'NR > 1 && $7 == "unsupported" { n++ } END { print n + 0 }' "$MM_AGENTS_CACHE")"
    MM_AGENTS_TODO=$((outdated + unsupported))
    if [[ "$MM_AGENTS_TODO" -gt 0 ]]; then
        detail="$outdated outdated"
        [[ "$unsupported" -eq 0 ]] || detail+=" · $unsupported unsupported"
        mm_line_warn 'AI agents' "$detail"
        mm_raise_state 1
    else
        mm_line_ok 'AI agents' "$total checked"
    fi
}

mm_agent_running() {
    local pattern="(^|/)$1( |\$)"
    mm_command_exists pgrep || return 1
    # Hermes runs as a desktop app and a Python module, never as "hermes".
    [[ "$1" != 'hermes' ]] || pattern+='|/Hermes\.app/|hermes_cli\.'
    pgrep -f "$pattern" >/dev/null 2>&1
}

mm_agent_update_one() {
    local id="$1" force="$2" row
    local label version channel package state path after command updater rc=0
    row="$(awk -F'|' -v id="$id" 'NR > 1 && $1 == id { print; exit }' "$MM_AGENTS_CACHE")"
    if [[ -z "$row" ]]; then
        mm_error "Agent not installed: $id"
        return 2
    fi
    IFS='|' read -r _ label version _ channel package state path _ _ <<<"$row"
    command="$(mm_agents_catalog | awk -F'|' -v id="$id" '$1 == id { print $3 }')"
    updater="$(mm_agents_catalog | awk -F'|' -v id="$id" '$1 == id { print $6 }')"

    case "$state" in
        ok)
            mm_ok "$label is up to date ($version)"
            return 0
            ;;
        unsupported)
            mm_error "$label is no longer supported. mm will not update it; see mm agents."
            return 2
            ;;
    esac
    if [[ "$force" -ne 1 ]] && mm_agent_running "$command"; then
        mm_warn "$label is running, skipped. Quit it first, or add --force."
        return 1
    fi

    mm_section "$label"
    case "$channel" in
        cask|formula) mm_brew upgrade "--$channel" "$package" </dev/null || rc=2 ;;
        npm) npm install --global "$package@latest" </dev/null || rc=2 ;;
        *)
            # shellcheck disable=SC2086
            "$path" $updater </dev/null || rc=2
            ;;
    esac
    if [[ "$rc" -ne 0 ]]; then
        mm_error "$label update failed; see the output above."
        return "$rc"
    fi

    after="$(mm_timeout 20 "$path" --version </dev/null 2>/dev/null | mm_agent_version || true)"
    if [[ "$after" == "$version" ]]; then
        mm_warn "$label is still $version after the update."
        return 1
    fi
    mm_ok "$label $version → $after"
}

mm_agents_update() {
    local target='' force=0 rc=0 one=0 id ids
    local search_path
    search_path="$(mm_agents_path)"
    local PATH="$search_path"

    while [[ $# -gt 0 ]]; do
        case "$1" in
            --all) target='--all' ;;
            --force) force=1 ;;
            -*) mm_error "Unknown agents option: $1"; return 64 ;;
            *) target="$1" ;;
        esac
        shift
    done
    if [[ -z "$target" ]]; then
        mm_error 'Usage: mm agents update <name>|--all [--force]'
        return 64
    fi

    mm_agents_scan
    ids="$target"
    if [[ "$target" == '--all' ]]; then
        ids="$(awk -F'|' 'NR > 1 && $7 == "outdated" { print $1 }' "$MM_AGENTS_CACHE")"
        if [[ -z "$ids" ]]; then
            mm_ok 'No agent to update'
            return 0
        fi
    fi
    for id in $ids; do
        one=0
        mm_agent_update_one "$id" "$force" || one=$?
        [[ "$one" -le "$rc" ]] || rc="$one"
    done
    mm_agents_scan
    return "$rc"
}

mm_agents_command() {
    case "${1:-show}" in
        show)
            mm_agents_show
            ;;
        update)
            shift
            mm_run_locked agents mm_agents_update "$@"
            ;;
        *)
            mm_error 'Usage: mm agents [update <name>|--all [--force]]'
            return 64
            ;;
    esac
}

mm_agents_security_item() {
    local mode="$1" label="$2" risk="$3" servers="$4"
    if [[ -n "$risk" ]]; then
        mm_line_warn "$label" "$risk"
        mm_raise_state 1
    elif [[ "$mode" == 'all' ]]; then
        mm_line_ok "$label" "no global bypass · $servers MCP servers"
    fi
}

mm_json_file_count() {
    { plutil -extract "$2" raw -o - "$1" 2>/dev/null || true; } | awk 'NF { n++ } END { print n + 0 }'
}

# Reads global settings only. "risky" prints problems, "all" prints every agent.
# ponytail: per-project settings and command-line flags are not inspected.
mm_agents_security_lines() {
    local mode="$1"
    local file risk top

    file="${CLAUDE_CONFIG_DIR:-$HOME/.claude}/settings.json"
    if [[ -f "$file" ]]; then
        risk=''
        if grep -Eq '"defaultMode"[[:space:]]*:[[:space:]]*"bypassPermissions"' "$file"; then
            risk='runs without asking permission'
        fi
        mm_agents_security_item "$mode" 'Claude access' "$risk" "$(mm_json_file_count "$HOME/.claude.json" mcpServers)"
    fi

    file="${CODEX_HOME:-$HOME/.codex}/config.toml"
    if [[ -f "$file" ]]; then
        risk=''
        top="$(awk '/^\[/ { exit } { print }' "$file")"
        if printf '%s\n' "$top" | grep -Eq '^sandbox_mode[[:space:]]*=[[:space:]]*"danger-full-access"'; then
            risk='sandbox disabled'
        fi
        if printf '%s\n' "$top" | grep -Eq '^approval_policy[[:space:]]*=[[:space:]]*"never"'; then
            risk="${risk:+$risk · }never asks for approval"
        fi
        mm_agents_security_item "$mode" 'Codex access' "$risk" "$(grep -Ec '^\[mcp_servers\.[^.]+\]' "$file" || true)"
    fi

    file="$HOME/.cursor/cli-config.json"
    if [[ -f "$file" ]]; then
        risk=''
        if grep -Eq '"approvalMode"[[:space:]]*:[[:space:]]*"unrestricted"' "$file"; then
            risk='runs without asking permission'
        fi
        mm_agents_security_item "$mode" 'Cursor access' "$risk" "$(mm_json_file_count "$HOME/.cursor/mcp.json" mcpServers)"
    fi
}

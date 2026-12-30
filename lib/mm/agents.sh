#!/usr/bin/env bash

# AI coding agents: inventory, updates through the channel that installed them,
# and a read-only look at risky permission settings.
#
# The mm_tools_* functions work on a group, "agents" or "cloud". A group has a
# catalog (mm_<group>_catalog), a cache file and a command of the same name.

MM_TOOLS_TODO=0

# id|label|command|npm package|Homebrew reference|self-update arguments or download URL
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
        */*.app/Contents/*) rest="${path%%.app/Contents/*}"; printf 'app:%s\n' "${rest##*/}" ;;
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
        # Packages from a tap are listed as owner/tap/name.
        /^==> / && ($2 == name || $2 == name ":" || index($2 "\n", "/" name ":\n")) {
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

mm_tool_version_text() {
    local id="$1" path="$2"
    local args=(--version)
    case "$id" in
        kubectl) args=(version --client) ;;
        fly) args=(version) ;;
    esac
    mm_timeout 20 "$path" "${args[@]}" </dev/null 2>/dev/null
}

mm_tools_info() {
    local kind="$1" info name
    shift
    [[ $# -gt 0 ]] || return 0
    if info="$(mm_brew info "--$kind" "$@" 2>&1)" || [[ $# -eq 1 ]]; then
        printf '%s\n' "$info"
        return 0
    fi
    # One package that Homebrew refuses to load hides all the others.
    for name in "$@"; do
        mm_brew info "--$kind" "$name" 2>&1 || true
    done
}

# What the user has to do when mm cannot update a tool itself.
mm_tool_manual() {
    local channel="$1" reference="$2" updater="$3" info="$4" name refused
    name="${channel#*:}"
    case "$channel" in
        formula:*)
            if [[ "$reference" == cask:* ]]; then
                # Download first: a failed download must not leave the user without the tool.
                printf 'brew fetch --cask %s && brew uninstall --formula %s && brew install --cask %s\n' \
                    "${reference#*:}" "$name" "${reference#*:}"
                return 0
            fi
            refused="$(printf '%s\n' "$info" | sed -n "s|.*Refusing to load formula \([^ ]*/$name\) from untrusted tap.*|\1|p" | head -n 1)"
            [[ -z "$refused" ]] || printf 'brew trust --formula %s\n' "$refused"
            ;;
        self:)
            [[ "$updater" != https://* ]] || printf '%s\n' "$updater"
            ;;
    esac
}

# Slow probes for one agent, written to files so that agents run in parallel.
mm_agent_probe() {
    local id="$1" path="$2" channel="$3" package="$4" dir="$5"
    if [[ "$channel" == 'npm:' ]]; then
        mm_timeout 20 npm view "$package" version </dev/null 2>/dev/null | mm_agent_version > "$dir/$id.latest" &
    fi
    mm_tool_version_text "$id" "$path" > "$dir/$id.version"
    wait
}

mm_tools_scan() {
    local group="$1" cache="$MM_CACHE_DIR/$1"
    local id label command package reference updater manual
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
        # A formula whose reference is a cask has moved: only the cask gets updates.
        if [[ "$channel" == cask:* || ( "$channel" == formula:* && "$reference" != cask:* ) ]]; then
            reference="$channel"
        fi
        case "$reference" in
            cask:*) casks+=" ${reference#*:}" ;;
            formula:*) formulae+=" ${reference#*:}" ;;
        esac
        found+="$id|$label|$channel|$package|$reference|$path|$copies|$updater"$'\n'
    done < <("mm_${group}_catalog")

    if mm_brew_present; then
        # Package names never contain spaces, so splitting them is intended.
        # shellcheck disable=SC2086
        cask_info="$(mm_tools_info cask $casks)"
        # shellcheck disable=SC2086
        formula_info="$(mm_tools_info formula $formulae)"
    fi

    wait

    mkdir -p "$MM_CACHE_DIR"
    {
        mm_now
        while IFS='|' read -r id label channel package reference path copies updater; do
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

            manual="$(mm_tool_manual "$channel" "$reference" "$updater" "$info")"

            state='unknown'
            if [[ "$kind" == 'app' ]]; then
                state='bundled'
            elif [[ -n "$unsupported" ]]; then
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
            if [[ "$state" == 'unsupported' ]]; then
                case "$kind:$replacement" in
                    npm:*', already installed') manual="npm uninstall --global $name" ;;
                    *', already installed') manual="brew uninstall --$kind $name" ;;
                    *:'brew install '*) manual="$replacement" ;;
                esac
            fi
            printf '%s|%s|%s|%s|%s|%s|%s|%s|%s|%s|%s\n' "$id" "$label" "$version" "$latest" \
                "$kind" "$name" "$state" "$path" "$copies" "$replacement" "$manual"
        done <<<"$found"
    } > "$cache.$$"
    mv "$cache.$$" "$cache"
    rm -rf "$dir"
}

mm_agent_channel_name() {
    case "$1" in
        cask|formula) printf 'Homebrew' ;;
        npm) printf 'npm' ;;
        *) printf 'own updater' ;;
    esac
}

mm_tools_show() {
    local group="$1" cache="$MM_CACHE_DIR/$1"
    local id label version latest channel package state path copies replacement manual via
    MM_EXIT_STATE=0

    mm_tools_scan "$group"
    while IFS='|' read -r id label version latest channel package state path copies replacement manual; do
        via="$(mm_agent_channel_name "$channel")"
        case "$state" in
            ok)
                mm_line_ok "$label" "$version · $via"
                ;;
            outdated)
                mm_line_warn "$label" "$version → ${latest:-newer version} · $via"
                mm_hint "${manual:-mm $group update $id}"
                mm_raise_state 1
                ;;
            unsupported)
                mm_line_warn "$label" "$version · no longer supported"
                [[ -z "$replacement" ]] || mm_hint "Replacement: $replacement"
                mm_raise_state 1
                ;;
            bundled)
                mm_line_ok "$label" "${version:-unknown version} · updated with $package"
                ;;
            *)
                mm_line_info "$label" "${version:-unknown version} · latest version unknown · $via"
                [[ -z "$manual" ]] || mm_hint "$manual"
                ;;
        esac
        if [[ "$copies" -gt 1 ]]; then
            mm_hint "$copies copies in PATH; $path is the one used"
        fi
    done < <(tail -n +2 "$cache")

    if [[ "$(wc -l < "$cache")" -lt 2 ]]; then
        mm_info 'None found.'
    fi
    return "$MM_EXIT_STATE"
}

mm_agents_show() {
    mm_section 'AI AGENTS'
    mm_tools_show agents
}

mm_tools_status_line() {
    local label="$2" cache="$MM_CACHE_DIR/$1"
    local outdated unsupported total detail
    MM_TOOLS_TODO=0
    if [[ ! -s "$cache" ]]; then
        mm_line_disabled "$label" 'not checked yet'
        return 0
    fi
    total="$(awk -F'|' 'NR > 1 { n++ } END { print n + 0 }' "$cache")"
    outdated="$(awk -F'|' 'NR > 1 && $7 == "outdated" { n++ } END { print n + 0 }' "$cache")"
    unsupported="$(awk -F'|' 'NR > 1 && $7 == "unsupported" { n++ } END { print n + 0 }' "$cache")"
    MM_TOOLS_TODO=$((outdated + unsupported))
    if [[ "$MM_TOOLS_TODO" -gt 0 ]]; then
        detail="$outdated outdated"
        [[ "$unsupported" -eq 0 ]] || detail+=" · $unsupported unsupported"
        mm_line_warn "$label" "$detail"
        mm_raise_state 1
    else
        mm_line_ok "$label" "$total checked"
    fi
}

mm_agent_running() {
    local pattern="(^|/)$1( |\$)"
    mm_command_exists pgrep || return 1
    # Hermes runs as a desktop app and a Python module, never as "hermes".
    [[ "$1" != 'hermes' ]] || pattern+='|/Hermes\.app/|hermes_cli\.'
    pgrep -f "$pattern" >/dev/null 2>&1
}

mm_tool_update_one() {
    local group="$1" id="$2" force="$3" row
    local label version channel package state path manual after command updater rc=0
    row="$(awk -F'|' -v id="$id" 'NR > 1 && $1 == id { print; exit }' "$MM_CACHE_DIR/$group")"
    if [[ -z "$row" ]]; then
        mm_error "Not installed: $id"
        return 2
    fi
    IFS='|' read -r _ label version _ channel package state path _ _ manual <<<"$row"
    command="$("mm_${group}_catalog" | awk -F'|' -v id="$id" '$1 == id { print $3 }')"
    updater="$("mm_${group}_catalog" | awk -F'|' -v id="$id" '$1 == id { print $6 }')"

    case "$state" in
        ok)
            mm_ok "$label is up to date ($version)"
            return 0
            ;;
        unsupported)
            mm_error "$label is no longer supported. mm will not update it; see mm $group."
            return 2
            ;;
        bundled)
            mm_warn "$label comes with $package. Update $package instead."
            return 1
            ;;
    esac
    if [[ -z "$manual" && "$channel" == 'self' && -z "$updater" ]]; then
        manual='update it the way you installed it'
    fi
    if [[ -n "$manual" ]]; then
        mm_warn "mm cannot update $label by itself. Do this:"
        mm_hint "$manual"
        [[ "$manual" != 'brew '* ]] || mm_hint "or let mm run it: mm $group fix $id"
        return 1
    fi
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

    after="$(mm_tool_version_text "$id" "$path" | mm_agent_version || true)"
    if [[ "$after" == "$version" ]]; then
        mm_warn "$label is still $version after the update."
        return 1
    fi
    mm_ok "$label $version → $after"
}

# Runs the steps of mm_tool_manual, stopping at the first failure. Only brew and
# npm are accepted, and nothing goes through a shell.
mm_tool_run_steps() {
    local rest="$1" step
    local -a words
    while [[ -n "$rest" ]]; do
        step="${rest%% && *}"
        IFS=' ' read -r -a words <<<"$step"
        mm_info "$step"
        case "${words[0]}" in
            # Moving a package must not remove what its new version needs.
            brew) HOMEBREW_NO_AUTOREMOVE=1 mm_brew "${words[@]:1}" </dev/null ;;
            npm) npm "${words[@]:1}" </dev/null ;;
            *) false ;;
        esac || {
            mm_error 'This step failed; see the output above. To finish in Terminal:'
            mm_hint "$rest"
            return 2
        }
        [[ "$rest" == *' && '* ]] || return 0
        rest="${rest#* && }"
    done
}

mm_tools_fix() {
    local group="$1" id="${2:-}" row label state manual command
    local search_path
    search_path="$(mm_agents_path)"
    local PATH="$search_path"
    if [[ -z "$id" || $# -gt 2 ]]; then
        mm_error "Usage: mm $group fix <name>"
        return 64
    fi

    # Scan again: never run a command read from an old cache file.
    mm_tools_scan "$group"
    row="$(awk -F'|' -v id="$id" 'NR > 1 && $1 == id { print; exit }' "$MM_CACHE_DIR/$group")"
    if [[ -z "$row" ]]; then
        mm_error "Not installed: $id"
        return 2
    fi
    IFS='|' read -r _ label _ _ _ _ state _ _ _ manual <<<"$row"
    if [[ "$state" == 'ok' || ( "$manual" != 'brew '* && "$manual" != 'npm '* ) ]]; then
        mm_info "Nothing to run for $label."
        [[ "$manual" != https://* || "$state" == 'ok' ]] || mm_hint "$manual"
        return 0
    fi
    command="$("mm_${group}_catalog" | awk -F'|' -v id="$id" '$1 == id { print $3 }')"
    if mm_agent_running "$command"; then
        mm_warn "$label is running, skipped. Quit it first."
        return 1
    fi
    mm_section "$label"
    mm_tool_run_steps "$manual" || return
    mm_tools_scan "$group"
    mm_ok "$label done"
}

mm_tools_update() {
    local group="$1"
    local target='' force=0 rc=0 one=0 id ids
    local search_path
    search_path="$(mm_agents_path)"
    local PATH="$search_path"
    shift

    while [[ $# -gt 0 ]]; do
        case "$1" in
            --all) target='--all' ;;
            --force) force=1 ;;
            -*) mm_error "Unknown $group option: $1"; return 64 ;;
            *) target="$1" ;;
        esac
        shift
    done
    if [[ -z "$target" ]]; then
        mm_error "Usage: mm $group update <name>|--all [--force]"
        return 64
    fi

    mm_tools_scan "$group"
    ids="$target"
    if [[ "$target" == '--all' ]]; then
        ids="$(awk -F'|' 'NR > 1 && $7 == "outdated" { print $1 }' "$MM_CACHE_DIR/$group")"
        if [[ -z "$ids" ]]; then
            mm_ok 'Nothing to update'
            return 0
        fi
    fi
    for id in $ids; do
        one=0
        mm_tool_update_one "$group" "$id" "$force" || one=$?
        [[ "$one" -le "$rc" ]] || rc="$one"
    done
    mm_tools_scan "$group"
    return "$rc"
}

mm_agents_update() {
    mm_tools_update agents "$@"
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
        fix)
            shift
            mm_run_locked agents mm_tools_fix agents "$@"
            ;;
        *)
            mm_error 'Usage: mm agents [update <name>|--all [--force] | fix <name>]'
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

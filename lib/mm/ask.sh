#!/usr/bin/env bash

# On this Mac, Apple's model only finds what a question is about and mm answers
# with its own checks. Claude and Codex may word an answer from facts mm collects.
# Commands they suggest are printed when they are in this list. None is ever run.
mm_ask_commands() {
    printf '%s\n' 'mm storage' 'mm agents' 'mm agents update --all' 'mm cloud' 'mm update' \
        'mm upgrade' 'mm upgrade --casks' 'mm security' 'mm doctor' 'mm schedule enable daily'
}

# What mm itself advises for each problem.
mm_remedy() {
    case "$1" in
        Disk) printf 'Free up space. See the largest folders with: mm storage' ;;
        Memory) printf 'Quit apps you are not using.' ;;
        Formulae) printf 'Upgrade formulae with: mm upgrade' ;;
        Casks) printf 'Upgrade casks with: mm upgrade --casks' ;;
        'AI agents') printf 'See which agents need attention with: mm agents' ;;
        'Cloud CLIs') printf 'See which cloud tools need attention with: mm cloud' ;;
        'Time Machine') printf 'Connect the backup disk or NAS, then start a backup in System Settings.' ;;
        FileVault) printf 'Turn on FileVault in System Settings > Privacy & Security.' ;;
        'Daily check') printf 'Load the schedule with: mm schedule enable daily' ;;
        *access) printf 'Review the permission settings of this agent.' ;;
    esac
}

# Labels and values from the dashboard, most serious first. No user name, host
# name, path or address.
mm_ask_facts() {
    local want line state label value rest remedy
    for want in error warn ok; do
        for line in "${MM_SNAP_LINES[@]+"${MM_SNAP_LINES[@]}"}"; do
            state="${line%%|*}"
            [[ "$state" == "$want" ]] || continue
            rest="${line#*|}"
            label="${rest%%|*}"
            value="${rest#*|}"
            if [[ "$state" == 'ok' ]]; then
                printf 'OK %s: %s\n' "$label" "$value"
            else
                remedy="$(mm_remedy "$label")"
                [[ "$state" == 'warn' ]] || printf 'MOST URGENT '
                printf 'PROBLEM %s: %s.%s\n' "$label" "$value" "${remedy:+ Advice: $remedy}"
            fi
        done
    done
    if [[ -s "$MM_STORAGE_CACHE" ]]; then
        printf 'LARGEST MEASURED FOLDERS (only a part of what fills the disk):\n'
        while IFS='|' read -r label _ value _; do
            printf '%s: %s\n' "$label" "$(mm_format_kb "$value")"
        done < <(tail -n +2 "$MM_STORAGE_CACHE" | head -n 8)
    fi
}

# Prints the checks named in $1 (one label per line, * for all), most serious first.
mm_ask_answer() {
    local wanted="$1"
    local want line rest label value remedy
    for want in error warn ok; do
        # "Everything" means everything that needs attention.
        [[ "$want" != 'ok' || "$wanted" != '*' || "$MM_EXIT_STATE" -eq 0 ]] || continue
        for line in "${MM_SNAP_LINES[@]+"${MM_SNAP_LINES[@]}"}"; do
            [[ "${line%%|*}" == "$want" ]] || continue
            rest="${line#*|}"
            label="${rest%%|*}"
            value="${rest#*|}"
            [[ "$wanted" == '*' ]] || grep -Fxq -- "$label" <<<"$wanted" || continue
            case "$want" in
                error) mm_line_error "$label" "$value" ;;
                warn) mm_line_warn "$label" "$value" ;;
                *) mm_line_ok "$label" "$value" ;;
            esac
            remedy="$(mm_remedy "$label")"
            [[ "$want" == 'ok' || -z "$remedy" ]] || mm_hint "$remedy"
        done
    done
}

mm_ask_schema() {
    printf '{"type":"object","properties":{"answer":{"type":"string"},"actions":{"type":"array","items":{"type":"string","enum":%s}}},"required":["answer","actions"],"additionalProperties":false}' \
        "$(mm_json_names "$(mm_ask_commands)")"
}

mm_ask_run() {
    local provider="$1" prompt="$2" dir="$3"
    local search_path
    search_path="$(mm_agents_path)"
    local PATH="$search_path"
    case "$provider" in
        claude)
            (cd "$dir" && printf '%s' "$prompt" | mm_timeout 120 claude -p --safe-mode --tools '' \
                --no-session-persistence --model haiku --output-format json \
                --json-schema "$(mm_ask_schema)" > raw.json) || return
            plutil -extract structured_output json -o "$dir/out.json" "$dir/raw.json" >/dev/null
            ;;
        codex)
            mm_ask_schema > "$dir/schema.json"
            (cd "$dir" && printf '%s' "$prompt" | mm_timeout 120 codex exec --sandbox read-only --ephemeral \
                --skip-git-repo-check --ignore-user-config --output-schema schema.json \
                -o out.json - >/dev/null 2>error.txt) || return
            ;;
    esac
}

mm_ask_local() {
    local question="$1" bin labels
    bin="${MM_EXTRA_BIN:-$(mm_menubar_bin)}"
    [[ -x "$bin" ]] || {
        mm_error 'Questions need the menu extra. Run: mm menubar enable'
        return 2
    }
    labels="$(printf '%s' "$question" | mm_timeout 60 "$bin" --ask)" || return 2
    if [[ -z "$labels" ]]; then
        mm_info 'mm only knows about the state of this Mac. Try: mm ask "What should I do first?"'
        return 0
    fi
    mm_ask_answer "$labels"
}

mm_ask() {
    local provider explain=0 yes=0 preview=0 question='' facts language prompt dir reply action count i rc=0
    provider="$(mm_config_get ai_provider)"

    while [[ $# -gt 0 ]]; do
        case "$1" in
            --explain) explain=1 ;;
            --yes) yes=1 ;;
            --preview) preview=1 ;;
            --with) provider="${2:-}"; shift || true ;;
            -*) mm_error "Unknown option: $1"; return 64 ;;
            *) question="${question:+$question }$1" ;;
        esac
        [[ $# -eq 0 ]] || shift
    done
    if [[ "$explain" -eq 1 ]]; then
        question="${question:-Explain what needs attention on this Mac, most urgent first.}"
    fi
    if [[ -z "$question" ]]; then
        mm_error 'Usage: mm ask [--with local|claude|codex] [--preview] [--yes] "question"'
        return 64
    fi
    mm_config_validate ai_provider "$provider" || return 64

    mm_status_json >/dev/null || true
    if [[ "$provider" == 'local' ]]; then
        [[ "$preview" -ne 1 ]] || { mm_info 'Nothing is sent: this is answered on this Mac.'; return 0; }
        if [[ "$explain" -eq 1 ]]; then
            mm_ask_answer '*'
            return 0
        fi
        mm_ask_local "$question"
        return
    fi
    facts="$(mm_ask_facts)"
    language="$(mm_ask_language)"
    prompt="You explain the state of a Mac to its owner, in $language. Use only the facts you are given. If they do not answer the question, say so. Never invent a cause, a figure or a consequence. A line starting with PROBLEM needs action; its advice is correct, so translate it without changing its meaning. A line starting with OK needs no action: do not advise anything about it. Start with the line marked MOST URGENT if there is one. Three short sentences at most, plain text without lists or markdown. Keep mm commands as written.
FACTS:
$facts

QUESTION: $question
Answer in $language."

    if [[ "$preview" -eq 1 ]]; then
        printf '%s\n' "$prompt"
        return 0
    fi

    if [[ "$yes" -ne 1 ]]; then
        mm_info "This text will be sent to $provider:"
        printf '%s\n\n' "$prompt"
        if [[ ! -t 0 ]]; then
            mm_error 'Not sent. Add --yes to confirm.'
            return 2
        fi
        read -r -p 'Send? [y/N] ' reply
        [[ "$reply" == 'y' || "$reply" == 'Y' ]] || return 0
    fi

    dir="$(mktemp -d)"
    mm_ask_run "$provider" "$prompt" "$dir" || rc=$?
    if [[ "$rc" -eq 0 ]]; then
        plutil -extract answer raw -o - "$dir/out.json" || rc=2
        count="$(plutil -extract actions raw -o - "$dir/out.json" 2>/dev/null || printf 0)"
        for ((i = 0; i < count; i++)); do
            action="$(plutil -extract "actions.$i" raw -o - "$dir/out.json")"
            if mm_ask_commands | grep -Fxq -- "$action"; then
                mm_hint "$action"
            fi
        done
    fi
    if [[ "$rc" -ne 0 ]]; then
        mm_error "No answer from $provider."
        [[ ! -s "$dir/error.txt" ]] || tail -n 3 "$dir/error.txt"
        rc=2
    fi
    rm -rf "$dir"
    return "$rc"
}

mm_ask_language() {
    local language
    language="$(mm_config_get language)"
    [[ "$language" != 'system' ]] || language="$(defaults read -g AppleLocale 2>/dev/null || true)"
    case "$language" in
        fr*) printf 'French' ;;
        *) printf 'English' ;;
    esac
}

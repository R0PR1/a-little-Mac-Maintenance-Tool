#!/usr/bin/env bash

mm_brew() {
    local brew_bin
    brew_bin="$(mm_brew_bin)" || return 1
    # `brew outdated` may otherwise run `brew update`, and status must not mutate.
    HOMEBREW_NO_AUTO_UPDATE=1 "$brew_bin" "$@"
}

mm_brew_present() {
    mm_brew_bin >/dev/null 2>&1
}

MM_BREW_FORMULAE=''
MM_BREW_CASKS=''

mm_count_lines() {
    printf '%s' "$1" | awk 'NF { n++ } END { print n + 0 }'
}

mm_brew_outdated_line() {
    local label="$1"
    local names="$2"
    local count
    count="$(mm_count_lines "$names")"
    if [[ "$count" -gt 0 ]]; then
        mm_line_warn "$label" "$count outdated"
        mm_raise_state 1
    else
        mm_line_ok "$label" 'up to date'
    fi
}

mm_brew_status() {
    MM_BREW_FORMULAE=''
    MM_BREW_CASKS=''

    if ! mm_brew_present; then
        mm_line_disabled 'Homebrew' 'not installed'
        return 0
    fi

    if ! MM_BREW_FORMULAE="$(mm_brew outdated --formula 2>/dev/null)" ||
        ! MM_BREW_CASKS="$(mm_brew outdated --cask 2>/dev/null)"; then
        mm_line_warn 'Homebrew' 'brew outdated failed'
        mm_raise_state 1
        return 0
    fi

    mm_line_ok 'Homebrew' 'healthy'
    mm_brew_outdated_line 'Formulae' "$MM_BREW_FORMULAE"
    mm_brew_outdated_line 'Casks' "$MM_BREW_CASKS"
}

mm_brew_update() {
    local rc=0

    if ! mm_brew_present; then
        mm_error 'Homebrew is not installed.'
        return 2
    fi

    mm_section 'HOMEBREW UPDATE'
    if ! mm_brew update; then
        mm_error 'brew update failed. The lists below use older metadata.'
        rc=2
    fi

    mm_section 'Formulae'
    mm_brew outdated --formula || rc=2

    mm_section 'Casks'
    mm_brew outdated --cask || rc=2

    return "$rc"
}

mm_brew_upgrade() {
    local upgrade_casks=0
    local rc=0
    local cleanup
    local configured_casks

    if ! mm_brew_present; then
        mm_error 'Homebrew is not installed.'
        return 2
    fi

    while [[ $# -gt 0 ]]; do
        case "$1" in
            --casks|--cask)
                upgrade_casks=1
                ;;
            --formulae-only|--no-casks)
                upgrade_casks=0
                ;;
            -h|--help)
                mm_error 'Usage: mm upgrade [--casks]'
                return 64
                ;;
            *)
                mm_error "Unknown upgrade option: $1"
                return 64
                ;;
        esac
        shift
    done

    configured_casks="$(mm_config_get upgrade_casks)"
    cleanup="$(mm_config_get cleanup)"

    if [[ "$configured_casks" == 'true' ]]; then
        upgrade_casks=1
    fi

    mm_section 'HOMEBREW UPGRADE'
    mm_brew update || rc=2
    mm_brew upgrade --formula || rc=2

    if [[ "$upgrade_casks" -eq 1 ]]; then
        mm_brew upgrade --cask || rc=2
    else
        mm_info 'Casks skipped (enable with mm config set upgrade_casks true or mm upgrade --casks)'
    fi

    if [[ "$rc" -ne 0 ]]; then
        mm_error 'Homebrew reported a failure. Cleanup skipped; see the output above.'
        return "$rc"
    fi

    if [[ "$cleanup" == 'true' ]]; then
        mm_brew cleanup || rc=2
    fi
    return "$rc"
}

mm_brew_doctor_summary() {
    local prefix doctor_out doctor_status=0

    if ! mm_brew_present; then
        mm_line_disabled 'Homebrew' 'not installed'
        return 0
    fi

    prefix="$(mm_homebrew_prefix)"
    mm_line_ok 'Prefix' "$prefix"
    mm_line_ok 'Binary' "$(mm_brew_bin)"

    doctor_out="$(mm_brew doctor 2>&1)" || doctor_status=$?
    if [[ "$doctor_status" -eq 0 ]]; then
        mm_line_ok 'brew doctor' 'ready to brew'
    else
        mm_line_warn 'brew doctor' 'reported warnings'
        mm_raise_state 1
        printf '%s\n' "$doctor_out"
    fi
}

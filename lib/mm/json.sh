#!/usr/bin/env bash

mm_json_escape() {
    local s="$1"
    s="${s//\\/\\\\}"
    s="${s//\"/\\\"}"
    s="${s//$'\n'/\\n}"
    s="${s//$'\r'/\\r}"
    s="${s//$'\t'/\\t}"
    printf '%s' "$s"
}

mm_json_str() {
    printf '"%s"' "$(mm_json_escape "$1")"
}

mm_snap_lookup() {
    local want="$1"
    local line state label value
    for line in "${MM_SNAP_LINES[@]+"${MM_SNAP_LINES[@]}"}"; do
        state="${line%%|*}"
        rest="${line#*|}"
        label="${rest%%|*}"
        value="${rest#*|}"
        if [[ "$label" == "$want" ]]; then
            printf '%s\t%s\n' "$state" "$value"
            return 0
        fi
    done
    return 1
}

mm_json_item() {
    local label="$1"
    local found state value
    if ! found="$(mm_snap_lookup "$label")"; then
        printf 'null'
        return 0
    fi
    state="${found%%$'\t'*}"
    value="${found#*$'\t'}"
    printf '{"state":%s,"detail":%s}' "$(mm_json_str "$state")" "$(mm_json_str "$value")"
}

mm_json_disk() {
    local found state value pct free
    if ! found="$(mm_snap_lookup Disk)"; then
        printf 'null'
        return 0
    fi
    state="${found%%$'\t'*}"
    value="${found#*$'\t'}"
    pct="$(printf '%s' "$value" | grep -Eo '^[0-9]+' || true)"
    free="$(printf '%s' "$value" | sed -n 's/^[0-9]*% · \(.*\) free$/\1/p')"
    printf '{"state":%s,"percent":%s,"free":%s,"detail":%s}' \
        "$(mm_json_str "$state")" \
        "${pct:-null}" \
        "$(mm_json_str "${free}")" \
        "$(mm_json_str "$value")"
}

mm_json_battery() {
    local found state value pct
    if ! found="$(mm_snap_lookup Battery)"; then
        printf 'null'
        return 0
    fi
    state="${found%%$'\t'*}"
    value="${found#*$'\t'}"
    pct="$(printf '%s' "$value" | grep -Eo '^[0-9]+' || true)"
    if [[ -n "$pct" ]]; then
        printf '{"state":%s,"percent":%s,"detail":%s}' \
            "$(mm_json_str "$state")" "$pct" "$(mm_json_str "$value")"
    else
        printf '{"state":%s,"percent":null,"detail":%s}' \
            "$(mm_json_str "$state")" "$(mm_json_str "$value")"
    fi
}

mm_json_homebrew() {
    local brew_found brew_state formulae_found formulae_detail formulae_n
    local casks_found casks_detail casks_n
    if ! brew_found="$(mm_snap_lookup Homebrew)"; then
        printf 'null'
        return 0
    fi
    brew_state="${brew_found%%$'\t'*}"
    formulae_n=0
    casks_n=0
    if formulae_found="$(mm_snap_lookup Formulae)"; then
        formulae_detail="${formulae_found#*$'\t'}"
        if [[ "$formulae_detail" =~ ^([0-9]+)\ outdated$ ]]; then
            formulae_n="${BASH_REMATCH[1]}"
        fi
    fi
    if casks_found="$(mm_snap_lookup Casks)"; then
        casks_detail="${casks_found#*$'\t'}"
        if [[ "$casks_detail" =~ ^([0-9]+)\ outdated$ ]]; then
            casks_n="${BASH_REMATCH[1]}"
        fi
    fi
    printf '{"state":%s,"formulae_outdated":%s,"casks_outdated":%s,"formulae":%s,"casks":%s}' \
        "$(mm_json_str "$brew_state")" "$formulae_n" "$casks_n" \
        "$(mm_json_names "$MM_BREW_FORMULAE")" "$(mm_json_names "$MM_BREW_CASKS")"
}

# Recorded lines as JSON. With "problems", only warnings and errors.
mm_json_lines() {
    local only="$1"
    local line state label value rest first=1
    printf '['
    for line in "${MM_SNAP_LINES[@]+"${MM_SNAP_LINES[@]}"}"; do
        state="${line%%|*}"
        if [[ "$only" == 'problems' && "$state" != 'warn' && "$state" != 'error' ]]; then
            continue
        fi
        rest="${line#*|}"
        label="${rest%%|*}"
        value="${rest#*|}"
        [[ "$first" -eq 1 ]] || printf ','
        first=0
        printf '{"label":%s,"detail":%s,"state":%s}' \
            "$(mm_json_str "$label")" \
            "$(mm_json_str "$value")" \
            "$(mm_json_str "$state")"
    done
    printf ']'
}

mm_json_names() {
    local name first=1
    printf '['
    while IFS= read -r name; do
        [[ -n "$name" ]] || continue
        [[ "$first" -eq 1 ]] || printf ','
        first=0
        mm_json_str "$name"
    done <<<"$1"
    printf ']'
}

# A cache file (first line: epoch, then a|b|c rows) as {"checked_at":..,"items":[{..}]}.
mm_json_table() {
    local file="$1"
    local row key first=1 first_key
    shift
    if [[ ! -s "$file" ]]; then
        printf 'null'
        return 0
    fi
    {
        IFS= read -r row
        printf '{"checked_at":%s,"items":[' "$row"
        while IFS= read -r row; do
            [[ "$first" -eq 1 ]] || printf ','
            first=0
            first_key=1
            printf '{'
            for key in "$@"; do
                [[ "$first_key" -eq 1 ]] || printf ','
                first_key=0
                printf '"%s":%s' "$key" "$(mm_json_str "${row%%|*}")"
                row="${row#*|}"
            done
            printf '}'
        done
        printf ']}'
    } < "$file"
}

mm_json_running() {
    local row job pid started
    if ! row="$(mm_run_lock_read)"; then
        printf 'null'
        return 0
    fi
    job="${row%%$'\t'*}"
    pid="$(printf '%s' "$row" | awk -F'\t' '{ print $2 }')"
    started="$(printf '%s' "$row" | awk -F'\t' '{ print $3 }')"
    printf '{"job":%s,"pid":%s,"started_at":%s}' \
        "$(mm_json_str "$job")" "$pid" "${started:-0}"
}

mm_json_hints() {
    local hint first=1
    printf '['
    for hint in "${MM_SNAP_HINTS[@]+"${MM_SNAP_HINTS[@]}"}"; do
        [[ "$first" -eq 1 ]] || printf ','
        first=0
        mm_json_str "$hint"
    done
    printf ']'
}

mm_json_overall() {
    case "${MM_EXIT_STATE:-0}" in
        0) printf 'healthy' ;;
        1) printf 'attention' ;;
        *) printf 'action' ;;
    esac
}

mm_json_bool() {
    if [[ "$1" == 'true' ]]; then
        printf 'true'
    else
        printf 'false'
    fi
}

mm_json_settings() {
    local daily_enabled weekly_enabled weekly_upgrade upgrade_casks
    local daily_hour daily_minute weekly_day weekly_hour weekly_minute
    daily_enabled="$(mm_config_get daily_enabled)"
    weekly_enabled="$(mm_config_get weekly_enabled)"
    weekly_upgrade="$(mm_config_get weekly_upgrade)"
    upgrade_casks="$(mm_config_get upgrade_casks)"
    daily_hour="$(mm_config_get daily_hour)"
    daily_minute="$(mm_config_get daily_minute)"
    weekly_day="$(mm_config_get weekly_day)"
    weekly_hour="$(mm_config_get weekly_hour)"
    weekly_minute="$(mm_config_get weekly_minute)"
    printf '{"daily_enabled":%s,"weekly_enabled":%s,"weekly_upgrade":%s,"upgrade_casks":%s,"daily_hour":%s,"daily_minute":%s,"weekly_day":%s,"weekly_hour":%s,"weekly_minute":%s,"weekly_agents":%s,"menubar_right":%s,"ai_provider":%s,"language":%s}' \
        "$(mm_json_bool "$daily_enabled")" \
        "$(mm_json_bool "$weekly_enabled")" \
        "$(mm_json_bool "$weekly_upgrade")" \
        "$(mm_json_bool "$upgrade_casks")" \
        "$((10#$daily_hour))" \
        "$((10#$daily_minute))" \
        "$((10#$weekly_day))" \
        "$((10#$weekly_hour))" \
        "$((10#$weekly_minute))" \
        "$(mm_json_bool "$(mm_config_get weekly_agents)")" \
        "$(mm_json_bool "$(mm_config_get menubar_right)")" \
        "$(mm_json_str "$(mm_config_get ai_provider)")" \
        "$(mm_json_str "$(mm_config_get language)")"
}

mm_status_json() {
    local overall payload
    # shellcheck disable=SC2034
    MM_RECORD=1
    # shellcheck disable=SC2034
    MM_COLOR_ENABLED=0
    MM_SNAP_LINES=()
    MM_SNAP_HINTS=()
    MM_SNAP_VERSION=''
    MM_SNAP_MODEL=''
    MM_SNAP_MACOS=''
    MM_SNAP_ARCH=''
    mm_status >/dev/null || true

    overall="$(mm_json_overall)"
    payload="$(cat <<EOF
{"version":$(mm_json_str "${MM_SNAP_VERSION:-$(mm_version_value)}"),"overall":$(mm_json_str "$overall"),"exit":${MM_EXIT_STATE:-0},"checked_at":$(mm_now),"running":$(mm_json_running),"host":{"model":$(mm_json_str "${MM_SNAP_MODEL:-Mac}"),"macos":$(mm_json_str "${MM_SNAP_MACOS:-unknown}"),"arch":$(mm_json_str "${MM_SNAP_ARCH:-$(uname -m)}")},"disk":$(mm_json_disk),"battery":$(mm_json_battery),"time_machine":$(mm_json_item 'Time Machine'),"homebrew":$(mm_json_homebrew),"automation":{"daily":$(mm_json_item 'Daily check'),"weekly":$(mm_json_item 'Weekly upgrade')},"filevault":$(mm_json_item 'FileVault'),"issues":$(mm_json_lines problems),"checks":$(mm_json_lines all),"agents":$(mm_json_table "$MM_AGENTS_CACHE" id label version latest channel package state path copies replacement manual),"cloud":$(mm_json_table "$MM_CLOUD_CACHE" id label version latest channel package state path copies replacement manual),"storage":$(mm_json_table "$MM_STORAGE_CACHE" label kind kb path),"settings":$(mm_json_settings),"hints":$(mm_json_hints)}
EOF
)"
    mkdir -p "$MM_CACHE_DIR"
    # Write the cache before printing. A consumer that captures stdout in a pipe
    # and only drains after exit (Swift Process) can deadlock on tee(1).
    printf '%s\n' "$payload" > "$MM_STATUS_CACHE.$$"
    mv "$MM_STATUS_CACHE.$$" "$MM_STATUS_CACHE"
    printf '%s\n' "$payload"
    return "$MM_EXIT_STATE"
}

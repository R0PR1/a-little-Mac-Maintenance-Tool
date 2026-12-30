#!/usr/bin/env bash

mm_parse_thermal() {
    local output="$1"
    local limit

    if [[ -z "$output" ]]; then
        printf 'unknown\n'
        return 0
    fi

    if printf '%s\n' "$output" | grep -qi 'no thermal warning'; then
        printf 'normal\n'
        return 0
    fi

    limit="$(printf '%s\n' "$output" | awk -F= '/CPU_Speed_Limit/ { gsub(/[[:space:]]/, "", $2); print $2; exit }')"
    if [[ -n "$limit" && "$limit" =~ ^[0-9]+$ && $((10#$limit)) -lt 100 ]]; then
        printf 'throttled\n'
        return 0
    fi

    printf 'normal\n'
}

mm_parse_battery_percent() {
    local output="$1"
    local percent=""
    percent="$(printf '%s\n' "$output" | grep -Eo '[0-9]+%' | head -n 1 | tr -d '%')" || true
    printf '%s\n' "$percent"
}

# Newest completed backup in `defaults read ... Destinations`, as UTC text.
mm_parse_last_backup() {
    printf '%s\n' "$1" | awk '
        /SnapshotDates/ { inside = 1; next }
        inside && /\)/ { inside = 0 }
        inside && match($0, /[0-9]+-[0-9]+-[0-9]+ [0-9]+:[0-9]+:[0-9]+/) {
            stamp = substr($0, RSTART, RLENGTH)
            if (stamp > newest) newest = stamp
        }
        END { print newest }
    '
}

# / is the sealed system volume: its percentage stays low while the disk fills up.
mm_data_volume() {
    if [[ -d "${MM_DATA_VOLUME:-/System/Volumes/Data}" ]]; then
        printf '%s\n' "${MM_DATA_VOLUME:-/System/Volumes/Data}"
    else
        printf '/\n'
    fi
}

mm_disk_status() {
    local disk_pct disk_free warning critical volume

    volume="$(mm_data_volume)"
    disk_pct="$(df -Pk "$volume" 2>/dev/null | awk 'NR == 2 { gsub(/%/, "", $5); print $5 }')" || true
    disk_free="$(df -h "$volume" 2>/dev/null | awk 'NR == 2 { print $4 }')" || true
    warning="$(mm_config_get disk_warning)"
    critical="$(mm_config_get disk_critical)"

    if [[ -z "$disk_pct" || ! "$disk_pct" =~ ^[0-9]+$ ]]; then
        mm_line_disabled 'Disk' 'unavailable'
        return 0
    fi

    if [[ $((10#$disk_pct)) -ge $((10#$critical)) ]]; then
        mm_line_error 'Disk' "${disk_pct}% · ${disk_free:-?} free"
        mm_raise_state 2
    elif [[ $((10#$disk_pct)) -ge $((10#$warning)) ]]; then
        mm_line_warn 'Disk' "${disk_pct}% · ${disk_free:-?} free"
        mm_raise_state 1
    else
        mm_line_ok 'Disk' "${disk_pct}% · ${disk_free:-?} free"
    fi
}

mm_memory_status() {
    local level

    case "$(sysctl -n kern.memorystatus_vm_pressure_level 2>/dev/null || true)" in
        1) level='healthy' ;;
        2) level='warn' ;;
        4) level='critical' ;;
        *) level='unknown' ;;
    esac

    case "$level" in
        healthy)
            mm_line_ok 'Memory' 'healthy'
            ;;
        warn)
            mm_line_warn 'Memory' 'pressure'
            mm_raise_state 1
            ;;
        critical)
            mm_line_error 'Memory' 'critical pressure'
            mm_raise_state 2
            ;;
        *)
            mm_line_disabled 'Memory' 'unavailable'
            ;;
    esac
}

mm_thermal_status() {
    local enabled raw level

    enabled="$(mm_config_get check_thermal)"
    if [[ "$enabled" != 'true' ]]; then
        return 0
    fi

    if ! mm_command_exists pmset; then
        mm_line_disabled 'Thermal' 'unavailable'
        return 0
    fi

    raw="$(pmset -g therm 2>/dev/null || true)"
    level="$(mm_parse_thermal "$raw")"
    case "$level" in
        normal)
            mm_line_ok 'Thermal' 'normal'
            ;;
        throttled)
            mm_line_warn 'Thermal' 'throttled'
            mm_raise_state 1
            ;;
        *)
            mm_line_disabled 'Thermal' 'unavailable'
            ;;
    esac
}

mm_battery_status() {
    local enabled raw percent

    enabled="$(mm_config_get check_battery)"
    if [[ "$enabled" != 'true' ]]; then
        return 0
    fi

    if ! mm_command_exists pmset; then
        mm_line_disabled 'Battery' 'unavailable'
        return 0
    fi

    raw="$(pmset -g batt 2>/dev/null || true)"
    if ! printf '%s\n' "$raw" | grep -q 'InternalBattery'; then
        mm_line_disabled 'Battery' 'none'
        return 0
    fi

    percent="$(mm_parse_battery_percent "$raw")"
    if [[ -z "$percent" ]]; then
        mm_line_ok 'Battery' 'detected'
        return 0
    fi

    if [[ $((10#$percent)) -le 10 ]]; then
        mm_line_warn 'Battery' "${percent}%"
        mm_raise_state 1
    else
        mm_line_ok 'Battery' "${percent}%"
    fi
}

# Reads what macOS recorded about past backups. `tmutil latestbackup` would mount
# the destination first, which blocks for 30 seconds when a NAS is out of reach.
mm_time_machine_status() {
    local raw epoch days max_days

    if [[ "$(mm_config_get check_time_machine)" != 'true' ]]; then
        return 0
    fi

    if ! mm_command_exists tmutil; then
        mm_line_disabled 'Time Machine' 'unavailable'
        return 0
    fi

    if ! raw="$(defaults read /Library/Preferences/com.apple.TimeMachine Destinations 2>/dev/null)"; then
        if tmutil destinationinfo 2>/dev/null | grep -q '^ID'; then
            mm_line_disabled 'Time Machine' 'date needs Full Disk Access'
        else
            mm_line_warn 'Time Machine' 'not set up'
            mm_raise_state 1
        fi
        return 0
    fi

    epoch="$(mm_utc_to_epoch "$(mm_parse_last_backup "$raw")" || true)"
    if [[ -z "$epoch" ]]; then
        mm_line_warn 'Time Machine' 'no backup'
        mm_raise_state 1
        return 0
    fi

    days=$((($(mm_now) - epoch) / 86400))
    max_days="$(mm_config_get time_machine_warning_days)"
    if [[ "$days" -ge "$((10#$max_days))" ]]; then
        mm_line_warn 'Time Machine' "$(mm_format_age "$epoch" "$(mm_now)")"
        mm_raise_state 1
    else
        mm_line_ok 'Time Machine' "$(mm_format_age "$epoch" "$(mm_now)")"
    fi
}

mm_host_header() {
    local version model macos arch

    version="$(mm_version_value)"
    model='Mac'
    macos='unknown'
    arch="$(uname -m)"

    if mm_command_exists system_profiler; then
        model="$(system_profiler SPHardwareDataType 2>/dev/null | awk -F': ' '/Model Name/ { print $2; exit }')" || true
    fi
    if [[ -z "$model" ]]; then
        model='Mac'
    fi

    if mm_command_exists sw_vers; then
        macos="$(sw_vers -productVersion 2>/dev/null || true)"
    fi
    if [[ -z "$macos" ]]; then
        macos='unknown'
    fi

    if [[ "${MM_RECORD:-0}" == '1' ]]; then
        # Consumed by lib/mm/json.sh
        # shellcheck disable=SC2034
        MM_SNAP_VERSION="$version"
        # shellcheck disable=SC2034
        MM_SNAP_MODEL="$model"
        # shellcheck disable=SC2034
        MM_SNAP_MACOS="$macos"
        # shellcheck disable=SC2034
        MM_SNAP_ARCH="$arch"
    fi

    printf 'MM %s\n' "$version"
    printf '%s · macOS %s · %s\n' "$model" "$macos" "$arch"
}

mm_automation_status() {
    local daily_enabled weekly_enabled weekly_upgrade
    local daily_hour daily_minute weekly_day weekly_hour weekly_minute
    local daily_time weekly_time

    daily_enabled="$(mm_config_get daily_enabled)"
    weekly_enabled="$(mm_config_get weekly_enabled)"
    weekly_upgrade="$(mm_config_get weekly_upgrade)"
    daily_hour="$(mm_config_get daily_hour)"
    daily_minute="$(mm_config_get daily_minute)"
    weekly_day="$(mm_config_get weekly_day)"
    weekly_hour="$(mm_config_get weekly_hour)"
    weekly_minute="$(mm_config_get weekly_minute)"

    daily_time="$(mm_zero_pad "$daily_hour"):$(mm_zero_pad "$daily_minute")"
    weekly_time="$(mm_weekday_name "$weekly_day") $(mm_zero_pad "$weekly_hour"):$(mm_zero_pad "$weekly_minute")"

    if [[ "$daily_enabled" == 'true' ]]; then
        if mm_launchd_is_loaded daily; then
            mm_line_ok 'Daily check' "$daily_time"
        else
            mm_line_warn 'Daily check' "not loaded · $daily_time"
            mm_raise_state 1
        fi
    else
        mm_line_disabled 'Daily check' 'disabled'
    fi

    if [[ "$weekly_enabled" == 'true' && "$weekly_upgrade" == 'true' ]]; then
        if mm_launchd_is_loaded weekly; then
            mm_line_ok 'Weekly upgrade' "$weekly_time"
        else
            mm_line_warn 'Weekly upgrade' "not loaded · $weekly_time"
            mm_raise_state 1
        fi
    else
        mm_line_disabled 'Weekly upgrade' 'disabled'
    fi
}

mm_status() {
    if [[ "${1:-}" == '--json' ]]; then
        mm_status_json
        return
    fi

    local agents_todo=0 cloud_todo=0
    MM_EXIT_STATE=0
    mm_config_ensure
    mm_host_header

    mm_section 'AUTOMATION'
    mm_automation_status

    mm_section 'HOMEBREW'
    mm_brew_status

    mm_section 'SYSTEM'
    mm_disk_status
    mm_memory_status
    mm_thermal_status
    mm_battery_status
    mm_time_machine_status
    if [[ "$(mm_config_get check_macos)" == 'true' ]]; then
        mm_macos_status_line
    fi

    if [[ "$(mm_config_get check_agents)" == 'true' ]]; then
        mm_section 'AI AGENTS'
        mm_tools_status_line agents 'AI agents'
        agents_todo="$MM_TOOLS_TODO"
        mm_agents_security_lines risky
    fi

    if [[ "$(mm_config_get check_cloud)" == 'true' ]]; then
        MM_TOOLS_TODO=0
        mm_cloud_status
        cloud_todo="$MM_TOOLS_TODO"
    fi

    mm_section 'SECURITY'
    mm_security_status_lines

    printf '\n'
    case "$MM_EXIT_STATE" in
        0)
            mm_ok "$(mm_pad_label 'STATUS')OK"
            ;;
        1)
            mm_warn "$(mm_pad_label 'STATUS')ATTENTION"
            if [[ -n "$MM_BREW_FORMULAE" ]]; then
                mm_hint 'mm upgrade'
            fi
            if [[ "$agents_todo" -gt 0 ]]; then
                mm_hint 'mm agents'
            fi
            if [[ "$cloud_todo" -gt 0 ]]; then
                mm_hint 'mm cloud'
            fi
            if [[ "$(mm_config_get daily_enabled)" == 'true' ]] && ! mm_launchd_is_loaded daily; then
                mm_hint 'mm schedule enable daily'
            fi
            ;;
        *)
            mm_error "$(mm_pad_label 'STATUS')ACTION REQUIRED"
            mm_hint 'mm storage'
            mm_hint 'mm doctor'
            ;;
    esac

    return "$MM_EXIT_STATE"
}

mm_doctor() {
    MM_EXIT_STATE=0

    mm_section 'SYSTEM'
    if mm_command_exists sw_vers; then
        sw_vers || true
    fi
    uname -a || true
    df -h "$(mm_data_volume)" || true
    if mm_command_exists memory_pressure; then
        memory_pressure 2>/dev/null || true
    fi
    if mm_command_exists sysctl; then
        sysctl vm.swapusage 2>/dev/null || true
        sysctl vm.loadavg 2>/dev/null || true
    fi
    if mm_command_exists pmset; then
        pmset -g therm 2>/dev/null || true
        pmset -g batt 2>/dev/null || true
    fi
    if mm_command_exists tmutil; then
        tmutil destinationinfo 2>/dev/null || printf 'Time Machine: no destination\n'
    fi

    mm_section 'HOMEBREW'
    mm_brew_doctor_summary

    mm_section 'MACOS UPDATES'
    mm_macos_updates

    mm_security
    return "$MM_EXIT_STATE"
}

mm_logs() {
    local target="${1:-all}"
    mkdir -p "$MM_LOG_DIR"

    case "$target" in
        all)
            local found=0
            local file
            for file in "$MM_LOG_DIR"/*.log; do
                if [[ -e "$file" ]]; then
                    found=1
                    printf '\n==> %s <==\n' "$file"
                    tail -n 50 "$file"
                fi
            done
            if [[ "$found" -eq 0 ]]; then
                mm_info 'No logs yet. Enable a schedule with mm schedule enable daily.'
            fi
            ;;
        daily|weekly)
            local log_file="$MM_LOG_DIR/$target.log"
            if [[ -f "$log_file" ]]; then
                tail -n 100 "$log_file"
            else
                mm_info "No $target log yet."
            fi
            ;;
        --follow)
            touch "$MM_LOG_DIR/daily.log" "$MM_LOG_DIR/weekly.log"
            tail -f "$MM_LOG_DIR/daily.log" "$MM_LOG_DIR/weekly.log"
            ;;
        *)
            mm_error 'Usage: mm logs [daily|weekly|--follow]'
            return 64
            ;;
    esac
}

mm_internal() {
    local command="${1:-}"
    mkdir -p "$MM_LOG_DIR"

    case "$command" in
        daily)
            mm_run_locked "daily" mm_internal_daily
            ;;
        weekly)
            mm_run_locked "weekly" mm_internal_weekly
            ;;
        *)
            mm_error 'Unknown internal command.'
            return 64
            ;;
    esac
}

mm_internal_check() {
    local rc=0
    if mm_brew_present; then
        mm_brew_update || rc=$?
    else
        printf 'Homebrew not installed; skipped brew update.\n'
    fi
    if [[ "$(mm_config_get check_agents)" == 'true' ]]; then
        mm_agents_show || true
    fi
    if [[ "$(mm_config_get check_cloud)" == 'true' ]]; then
        # Versions only: this output goes to a log file.
        mm_cloud_command versions || true
    fi
    mm_check_remote_version || true
    return "$rc"
}

mm_internal_daily() {
    printf '=== %s daily ===\n' "$(date '+%Y-%m-%dT%H:%M:%S%z')"
    mm_internal_check
}

mm_internal_weekly() {
    local rc=0
    printf '=== %s weekly ===\n' "$(date '+%Y-%m-%dT%H:%M:%S%z')"
    if [[ "$(mm_config_get weekly_upgrade)" == 'true' ]]; then
        mm_brew_upgrade || rc=$?
    else
        mm_internal_check || rc=$?
    fi
    if [[ "$(mm_config_get weekly_agents)" == 'true' ]]; then
        mm_agents_update --all || rc=$?
    fi
    return "$rc"
}

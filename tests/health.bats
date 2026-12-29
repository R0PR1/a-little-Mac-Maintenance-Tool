#!/usr/bin/env bats

load helpers/test_helper

setup() {
    mm_test_setup
    load_mm_libs
}

@test "memory pressure comes from the kernel level" {
    [[ "$(MM_MOCK_MEMORY=1 mm_memory_status)" == *healthy* ]]
    [[ "$(MM_MOCK_MEMORY=2 mm_memory_status)" == *pressure* ]]
    [[ "$(MM_MOCK_MEMORY=4 mm_memory_status)" == *critical* ]]
}

@test "disk usage is read from the data volume, not the system volume" {
    mm_disk_status
    grep -q "df -Pk $MM_DATA_VOLUME" "$MM_MOCK_LOG"
}

@test "thermal parser variants" {
    [ "$(mm_parse_thermal 'Note: No thermal warning level so far')" = 'normal' ]
    [ "$(mm_parse_thermal $'CPU_Speed_Limit = 50\n')" = 'throttled' ]
    [ "$(mm_parse_thermal $'CPU_Speed_Limit = 100\n')" = 'normal' ]
}

@test "battery percent parser" {
    [ "$(mm_parse_battery_percent $'-InternalBattery-0\t94%; discharging\n')" = '94' ]
}

@test "last backup is the newest snapshot date, not an attempt" {
    raw="$(defaults read /Library/Preferences/com.apple.TimeMachine Destinations)"
    [ "$(mm_parse_last_backup "$raw")" = '2026-09-10 05:15:00' ]
    epoch="$(mm_utc_to_epoch '2026-09-10 05:15:00')"
    [ "$epoch" = '1789017300' ]
    [ "$(mm_format_age "$epoch" "$((epoch + 7200))")" = '2h ago' ]
}

@test "an old backup needs attention" {
    export MM_MOCK_TM_BACKUP='2024-09-10 05:15:00'
    run mm_time_machine_status
    [[ "$output" == '!'*"730d ago" ]]
}

@test "unreadable backup history is not reported as missing" {
    export MM_MOCK_TM_BACKUP=denied
    run mm_time_machine_status
    [[ "$output" == *"Full Disk Access"* ]]
}

@test "status never asks tmutil to mount the destination" {
    run "$MM_BIN" status
    ! grep -q latestbackup "$MM_MOCK_LOG"
}

@test "automatic update check defaults to on when macOS has not written the key" {
    export MM_MOCK_AUTO_CHECK=absent
    [[ "$(mm_macos_auto_update_state)" == 'check on · download on' ]]
}

@test "logs show a hint when empty" {
    run "$MM_BIN" logs
    [ "$status" -eq 0 ]
    [[ "$output" == *"No logs yet"* ]]
}

@test "logs daily reads the daily log" {
    printf 'hello-daily\n' > "$HOME/Library/Logs/mm/daily.log"
    run "$MM_BIN" logs daily
    [ "$status" -eq 0 ]
    [[ "$output" == *"hello-daily"* ]]
}

@test "unknown logs target is a usage error" {
    run "$MM_BIN" logs nope
    [ "$status" -eq 64 ]
}

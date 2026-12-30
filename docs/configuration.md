# Configuration

Location: `~/.config/mm/config`

The file is created on first use with the defaults below. `mm` parses it with `awk` and an allow-list. It is **never** `source`d, so a malicious value cannot execute code.

Permissions: `600`.

## Keys

| Key | Type | Default | Notes |
| --- | --- | --- | --- |
| `daily_enabled` | bool | `true` | Whether a daily check is desired |
| `daily_hour` | 0–23 | `09` | launchd hour |
| `daily_minute` | 0–59 | `15` | launchd minute |
| `weekly_enabled` | bool | `false` | Weekly LaunchAgent |
| `weekly_day` | 0–6 | `0` | Sunday = 0 |
| `weekly_hour` | 0–23 | `10` | |
| `weekly_minute` | 0–59 | `00` | |
| `weekly_upgrade` | bool | `false` | Weekly job may run `mm upgrade` |
| `upgrade_casks` | bool | `false` | Allow cask upgrades |
| `cleanup` | bool | `true` | `brew cleanup` after upgrade |
| `check_macos` | bool | `true` | Show automatic update policy on the dashboard |
| `check_battery` | bool | `true` | Hide battery on desktops automatically if none is present |
| `check_time_machine` | bool | `true` | |
| `check_thermal` | bool | `true` | |
| `disk_warning` | 0–100 | `80` | Must be **lower** than `disk_critical` |
| `disk_critical` | 0–100 | `90` | Dashboard exit 2 at or above this percent |
| `time_machine_warning_days` | 1–365 | `3` | Warn when the last backup is at least this old |
| `check_agents` | bool | `true` | Include AI agents in the daily check and the dashboard |
| `check_cloud` | bool | `true` | Include cloud CLI versions in the daily check and the dashboard |
| `weekly_agents` | bool | `false` | Weekly job may run `mm agents update --all` |
| `ai_provider` | `local`, `claude`, `codex` | `local` | Who answers `mm ask` and `mm explain` |
| `menubar_right` | bool | `true` | Put the menu extra next to Control Center |
| `language` | `system`, `en`, `fr` | `system` | Language of the menu extra, its guide and AI answers. `system` follows macOS. The terminal output stays in English |

Booleans must be exactly `true` or `false`.

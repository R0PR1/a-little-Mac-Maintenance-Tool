# Architecture

`bin/mm` is a thin command router. Every real behavior lives in `lib/mm/*.sh` so that parsers and policy can be unit-tested without a Mac.

```text
bin/mm
  ├─ output.sh        colors, status glyphs, TTY detection
  ├─ utils.sh         paths, version, Homebrew prefix, helpers
  ├─ config.sh        allow-listed ~/.config/mm/config
  ├─ brew.sh          brew update / upgrade / doctor summary
  ├─ health.sh        dashboard, doctor, logs, internal jobs
  ├─ macos.sh         softwareupdate list + automatic update policy
  ├─ security.sh      FileVault / SIP / Gatekeeper / firewall
  ├─ agents.sh        AI agent inventory and permission audit; versions and updates shared with cloud.sh
  ├─ cloud.sh         cloud CLI inventory, accounts, stored keys
  ├─ storage.sh       sizes of agent and developer folders
  ├─ ask.sh           mm ask / mm explain
  ├─ json.sh          mm status --json snapshot
  ├─ menubar.sh       mm menubar enable/disable
  ├─ launchd.sh       plist render, bootstrap / bootout / kickstart
  └─ self_update.sh   Homebrew vs git vs standalone
```

The macOS menu extra lives in `macos/` and is built by `scripts/build-menubar.sh`: `MmExtra.swift` (data, jobs, menu bar item), `MmWindows.swift` (SwiftUI panel and window) and `MmAsk.swift` (on-device model). It shows `mm status --json` and runs `mm` commands. Separately, the opt-in `LocalSnapshots.swift` check runs on a utility queue at menu refresh and activation. It uses UserDefaults for consent and the low-space latch, plus an exclusive file lock across instances. `mm-extra --render status.json folder` writes every screen as PNG.

## Installation

`make install` copies `bin/`, `lib/mm/`, `launchd/`, `completions/`, `macos/*.swift`, `skills/`, `scripts/build-menubar.sh`, and `VERSION` into `$(PREFIX)/share/mm` (default `~/.local/share/mm`) and writes a launcher at `$(PREFIX)/bin/mm`. The launcher `exec`s the real `bin/mm` with an absolute path.

`bin/mm` also follows symlinks before locating `lib/mm`, so a Homebrew `bin/mm` symlink still works.

`make link` skips the copy and points the launcher at the git checkout.

Homebrew installs via [`Formula/mm.rb`](../Formula/mm.rb): a wrapper in `#{prefix}/bin/mm` execs `libexec/bin/mm`. See [homebrew.md](homebrew.md).

## Data on disk

| Path | Role |
| --- | --- |
| `~/.config/mm/config` | User settings, mode `600`, never `source`d |
| `~/Library/Logs/mm/` | Daily / weekly stdout from launchd |
| `~/Library/LaunchAgents/io.mm.{daily,weekly}.plist` | Generated agents |
| `~/Library/Caches/mm/remote-version` | Cached remote version from self-update |
| `~/Library/Caches/mm/last-status.json` | Last `mm status --json` snapshot |
| `~/Library/Caches/mm/{agents,cloud,storage}` | Last `mm agents`, `mm cloud versions` and `mm storage` results. No account name |
| `~/Library/Caches/mm/run.lock` | Live job (pid) while update/upgrade/internal runs |
| `~/Library/LaunchAgents/io.mm.menubar.plist` | Menu extra |

## Safety boundaries

- Status, doctor, security, logs, and version never mutate packages or security settings.
- `mm upgrade` is the only public command that upgrades formulae.
- `mm agents update` is the only command that updates AI agents; weekly runs need `weekly_agents=true`.
- `mm cloud update` and `mm cloud fix` are the only commands that change cloud CLIs. `fix` runs only `brew` and `npm` steps that mm built itself. Account names are printed, never stored or sent.
- `mm ask` sends nothing to Claude or Codex without confirmation, and never runs what a model suggests.
- Cask upgrades require `--casks` or `upgrade_casks=true`.
- `mm internal weekly` calls `mm upgrade` only when `weekly_upgrade=true`.
- Tests prepend `tests/fixtures/bin` to `PATH` and set `HOME` to a tempdir.

## Homebrew layout

`mm` never assumes a single prefix:

1. `brew --prefix` if `brew` is on `PATH`
2. `/opt/homebrew/bin/brew` (Apple Silicon)
3. `/usr/local/bin/brew` (Intel)

## Exit codes

| Code | Meaning |
| --- | --- |
| 0 | Healthy / success |
| 1 | Attention (outdated packages, unloaded schedule, FileVault off, …) |
| 2 | Action required (critical disk, invalid operation, dirty git self-update) |
| 64 | Usage error |

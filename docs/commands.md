# Commands

`mm` with no arguments is `mm status`.

## `mm status`

Read-only dashboard. Exit `1` when something needs attention, `2` when a health check is critical (for example disk above `disk_critical`).

Sections: automation, Homebrew, system (disk, memory, thermal, battery, Time Machine, macOS update policy), AI agents, cloud CLIs, security (FileVault, SIP, Gatekeeper).

`mm status --json` (also `mm --json`) prints the same snapshot as a JSON object for the menu extra and writes `~/Library/Caches/mm/last-status.json`. Exit codes are unchanged.

Disk usage is read from the data volume. Time Machine dates come from macOS preferences, so an unreachable NAS cannot block the command. No check uses the network.

## `mm update`

Runs `brew update`, then lists outdated formulae and casks. Never upgrades. Exits `2` if Homebrew fails.

## `mm upgrade [--casks]`

1. `brew update`
2. `brew upgrade --formula`
3. `brew upgrade --cask` only if `--casks` was passed or `upgrade_casks=true`
4. `brew cleanup` if `cleanup=true` and every step above succeeded

Exits `2` if any step fails. Only one mm job runs at a time; a second one is refused.

## `mm agents`

Lists Claude Code, Codex, Gemini CLI, Cursor Agent, Antigravity, Hermes and Ollama: installed version, latest version, how each was installed, whether it was discontinued, and duplicate copies in `PATH`. Read-only. The dashboard reuses the result, which the daily check refreshes.

`mm agents update <name>|--all [--force]` updates through the channel that installed the agent: Homebrew, npm, or its own updater. An agent that is running is skipped unless you add `--force`. A discontinued agent is never updated.

`mm agents fix <name>` runs the command shown for a discontinued agent: install its replacement or, once that is there, remove the old one.

## `mm cloud`

Lists the cloud CLIs you have, then the account each one uses. `mm cloud versions` and `mm cloud accounts` print one part only. The dashboard reuses the versions, which the daily check refreshes.

`mm cloud update <name>|--all [--force]` works like `mm agents update`. When an update needs an administrator password or a move to another package, `mm` prints what to do and runs nothing. `mm cloud fix <name>` then runs the printed command. It only accepts `brew` and `npm` steps, works them out again first, stops at the first failure and says how to finish. A download is left to you. A CLI that comes with an app, such as Docker with OrbStack, is updated with that app.

`mm cloud accounts` reads the local files of AWS, Azure, Google Cloud, GitHub, Terraform, kubectl, Docker and Stripe:

- It shows what is recorded on the Mac. A session revoked by the service still appears, unless you add `--check`, which asks AWS, Azure, Google Cloud, GitHub and Kubernetes. Exit code 1 means that one of them did not confirm.
- In a terminal it follows variables such as `AWS_PROFILE`. The menu extra cannot see them.
- An active account whose name contains `prod` or `production` is marked `PRODUCTION`. An account ID alone does not reveal it.
- Names are only printed. They are not in the cache, the logs, `mm status --json` or what `mm ask` sends.
- `--json` prints the same lines for scripts.

## `mm storage`

Measures known AI agent and developer folders. Never deletes anything.

## `mm explain` and `mm ask "question"`

```text
mm explain
mm ask "Why is my disk full?"
mm ask --with claude|codex "..."
mm ask --preview "..."
```

By default, Apple's on-device model finds what the question is about (macOS 26, Apple Intelligence on, menu extra built), and mm answers with its own checks and advice. Nothing leaves the Mac, and `mm explain` needs no model at all. The small on-device model does not word answers because it got facts wrong in testing.

Claude and Codex are opt-in and write a full answer from the facts mm collected: mm prints the exact text and asks before sending it (`--yes` skips the question). Claude runs without tools and Codex in a read-only sandbox. Suggested commands are limited to a fixed list, and mm never runs them.

## `mm doctor`

Verbose, still non-mutating aside from Homebrew’s own `brew doctor`. Prints `sw_vers`, disk, memory pressure, thermal, battery, Time Machine, brew prefix, and the security report.

## `mm security`

FileVault, SIP, Gatekeeper, Application Firewall, the Software Update automatic-check policy, and global settings that let Claude Code, Codex or Cursor act without approval. Does not enable or disable anything.

## `mm logs [daily|weekly|--follow]`

Reads `~/Library/Logs/mm/`. `--follow` tails the daily and weekly logs.

## `mm config`

```text
mm config
mm config get <key>
mm config set <key> <value>
mm config reset <key>
```

Unknown keys exit `2`. Invalid values (bad booleans, hours outside 0–23, `disk_warning >= disk_critical`) exit `2`. Missing arguments exit `64`.

## `mm schedule`

```text
mm schedule status
mm schedule enable daily|weekly
mm schedule disable daily|weekly
mm schedule reload
```

Plists are rendered from `launchd/mm.*.plist.template` and loaded with `launchctl bootstrap` / `bootout` / `kickstart` in the `gui/$UID` domain.

## `mm menubar`

```text
mm menubar status
mm menubar enable
mm menubar disable
```

macOS only. `enable` builds the Swift files in `macos/` with `swiftc` (Xcode CLT), installs `~/Library/LaunchAgents/io.mm.menubar.plist`, and shows `mm` in the menu bar, in English or French.

- The item shows the number of problems: filled red when action is required, outlined orange for attention, plain when all is well, underlined while a job runs.
- Clicking it opens a panel with the most serious problem first. Each problem has its own button.
- The window holds the overview, AI agents, storage, Homebrew, security, settings, activity and this guide.
- With `menubar_right=true` it sits just left of Control Center, which macOS always keeps last. This uses an undocumented macOS preference.
- Right-click to quit until the next login.

After upgrading mm, rebuild: `mm menubar disable && mm menubar enable`. See also [user-guide.md](user-guide.md).

## `mm self-update`

Detects Homebrew, git checkout, or standalone install. Dirty git trees are refused. Prefix installs from `make install` are standalone copies; use `make link` if you want git self-update from a checkout.

## `mm version`

Prints `mm <semver>` from `VERSION`. If `~/Library/Caches/mm/remote-version` exists and is newer, mentions it. No network I/O.

## `mm internal daily|weekly`

Used by launchd. Not advertised in `mm help`.

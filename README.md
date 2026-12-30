# mm

**The state of your Mac and your AI agents, from the menu bar or the terminal.**

`mm` is the command you run when you want an honest snapshot of a Mac — outdated AI agents, Homebrew drift, disk pressure, FileVault, Time Machine — without surprise upgrades, `sudo`, or a cleaner that deletes your files.

<p align="center">
  <img src="docs/assets/menu-extra.png" alt="The mm panel under the menu bar, with the AI agents window behind it" width="880" />
</p>

<p align="center">
  <img alt="macOS" src="https://img.shields.io/badge/macOS-Intel%20%26%20Apple%20Silicon-81b29a?style=flat-square" />
  <img alt="license" src="https://img.shields.io/badge/license-MIT-f2cc8f?style=flat-square" />
  <img alt="shell" src="https://img.shields.io/badge/shell-Bash-14201c?style=flat-square" />
  <img alt="tests" src="https://img.shields.io/badge/tests-Bats%20%2B%20ShellCheck-81b29a?style=flat-square" />
  <img alt="menubar" src="https://img.shields.io/badge/menu%20extra-AppKit-81b29a?style=flat-square" />
</p>

```bash
mm              # same as mm status — read-only dashboard
mm update       # refresh Homebrew metadata, never upgrade
mm upgrade      # explicit formula upgrades (casks opt-in)
mm agents       # which AI coding agents are outdated
mm cloud        # cloud CLIs: versions, and the account each one uses
mm menubar enable
```

---

## Why it exists

Most “Mac maintenance” tools either do too much, or they hide mutations behind a green button.

`mm` does the opposite:

| Promise | What that means |
| --- | --- |
| **Safe by default** | `mm` never upgrades anything on its own, never calls `sudo`, never deletes user files. One opt-in switch can remove local Time Machine snapshots when the disk is nearly full. |
| **Explicit upgrades** | `mm update` reports. `mm upgrade` mutates. Weekly upgrades are **off** until you opt in. |
| **macOS-native** | `launchd`, menu extra AppKit, `pmset`, `tmutil`, `fdesetup` — not cron, not a black-box cleaner. |
| **Private** | Results stay on your Mac. `mm ask` and `mm explain` send them only if you choose Claude or Codex, and show the exact text first. |
| **Predictable exits** | `0` healthy · `1` attention · `2` action required · `64` usage error |

---

## Install

### Homebrew tap

This repo is the tap (not `homebrew/core`). See [docs/homebrew.md](docs/homebrew.md).

```bash
brew tap r0pr1/mm https://github.com/R0PR1/a-little-Mac-Maintenance-Tool
brew install r0pr1/mm/mm
```

This installs the latest release. Add `--HEAD` to build from `main` instead. Then:

```bash
mm schedule enable daily
mm menubar enable
```

### From a checkout

```bash
git clone https://github.com/R0PR1/a-little-Mac-Maintenance-Tool.git
cd a-little-Mac-Maintenance-Tool
make install
```

That copies the payload to `~/.local/share/mm` and writes a small launcher at `~/.local/bin/mm` (not a symlink to `bin/mm`, which would look for libraries in `~/.local/lib/mm`). Put `~/.local/bin` on your `PATH`.

```bash
make install PREFIX=$HOME/.local   # default
make reinstall                       # uninstall then install
make link                           # launcher pointing at this git checkout
make uninstall
```

Zsh completion lives in [`completions/_mm`](completions/_mm). With Homebrew or a fpath that includes the repo:

```zsh
fpath+=("$(pwd)/completions")
autoload -U compinit && compinit
```

Uninstall a source install with `make uninstall`. Configuration (`~/.config/mm/`) and logs (`~/Library/Logs/mm/`) are preserved. A local formula file is at [`Formula/mm.rb`](Formula/mm.rb).

---

## The dashboard

```text
MM 0.3.0
MacBook Pro · macOS 15.6 · arm64

AUTOMATION
✓ Daily check       09:15
− Weekly upgrade    disabled

HOMEBREW
✓ Homebrew          healthy
! Formulae          3 outdated
✓ Casks             up to date

SYSTEM
✓ Disk              54% · 421Gi free
✓ Memory            healthy
✓ Thermal           normal
✓ Battery           94%
✓ Time Machine      2h ago
✓ macOS updates     check on · download on · install on

AI AGENTS
! AI agents         2 outdated

CLOUD
✓ Cloud CLIs        5 checked

SECURITY
✓ FileVault
✓ SIP
✓ Gatekeeper

! STATUS            ATTENTION
  → mm upgrade
  → mm agents
```

Colors appear only when stdout is a TTY. Missing tools degrade to `unavailable` instead of crashing.

Machine-readable twin: `mm status --json` (also `mm --json`) writes `~/Library/Caches/mm/last-status.json` for the menu extra.

---

## AI agents

`mm agents` tracks Claude Code, Codex, Gemini CLI, Cursor Agent, Antigravity, Hermes and Ollama.

```bash
mm agents                  # installed and latest versions
mm agents update codex     # through the channel that installed it
mm agents update --all     # skips agents that are running
mm security                # flags agents set to act without approval
mm ask "why is my disk full?"
```

Weekly agent updates are **off** until you run `mm config set weekly_agents true` with the weekly schedule enabled.

By default, `mm ask` uses Apple's on-device model only to understand the question, then answers from its own checks. It needs macOS 26, Apple Intelligence and the menu extra.

---

## Cloud CLIs

`mm cloud` tracks AWS, Azure, Google Cloud, GitHub, GitLab, Terraform, kubectl, Docker, Vercel, Netlify, Cloudflare, Supabase, Firebase, Fly.io and Stripe. Only the ones you have are listed.

```text
CLOUD CLIS
! AWS               2.17.58 → 2.44.10 · own updater
  → https://awscli.amazonaws.com/AWSCLIV2.pkg
✓ GitHub            2.108.0 · Homebrew

CLOUD ACCOUNTS
! AWS               profile acme-prod · account 111122223333 · eu-west-1 · signed in · PRODUCTION
✓ Azure             me@contoso.test · tenant Contoso · Shop
```

```bash
mm cloud versions          # versions only
mm cloud accounts          # which account, tenant or profile is in use
mm cloud --check           # also ask each service whether the access still works
mm cloud update gh         # through the channel that installed it
mm cloud fix az            # run the command mm shows when a plain update is not enough
```

Accounts come from the files the CLIs keep on your Mac. Those names can reveal your clients, so `mm` never caches, logs or sends them, and the menu extra hides them until you ask.

---

## Menu extra (macOS)

`mm` sits next to Control Center and shows how many things need attention: filled red for action required, outlined orange for attention, plain when all is well, underlined while a job runs. The panel lists the most serious problem first, each with its own button. In English or French: it follows macOS, or the language you pick in **Settings**.

```bash
mm menubar enable
mm menubar status
mm menubar disable
```

Requires **Xcode Command Line Tools** (`swiftc`). The window holds the overview, AI agents, cloud CLIs, storage, Homebrew, security, settings, activity and guide.

After `git pull`, `make reinstall`, or `brew upgrade mm`, rebuild the extra:

```bash
mm menubar disable && mm menubar enable
```

### Optional local Time Machine cleanup

In **mm → Settings → Automation**, enable **Remove local Time Machine snapshots below 100 GB free**. This per-user switch is off by default. Turn it off there to prevent future attempts. Enabling it can immediately remove **all local restore points on the startup disk**. External backups and Time Machine settings are untouched.

The switch uses the current macOS user’s Boolean preference `autoRemoveLocalSnapshots` in `io.mm.extra`. If configured using macOS `defaults`, restart the menu extra to apply it immediately.

While the menu extra runs, it checks at activation and on existing refreshes (including startup and roughly every five minutes). It uses available filesystem blocks on `/`, excluding purgeable estimates. Below 100,000,000,000 bytes it requires a recognized local snapshot, an idle backup and a second low reading before running `/usr/bin/tmutil deletelocalsnapshots /`. Missing or ambiguous data skips cleanup. The CLI alone never triggers it.

Settings shows the current check and last attempt. Even after an error, another attempt requires a reading at or above 100 GB followed by a low reading. Review macOS permissions if access is denied. No elevation or additional scheduled job is used.

---

## Commands

| Command | Mutates? | Purpose |
| --- | :---: | --- |
| `mm` / `mm status` | no | Concise health dashboard |
| `mm status --json` | no | Snapshot for the menu extra (+ cache file) |
| `mm update` | metadata only | `brew update` + list outdated formulae and casks |
| `mm upgrade` | yes | Upgrade formulae. Casks only with `--casks` or `upgrade_casks=true` |
| `mm agents` | no | Versions of your AI coding agents, and which are outdated or discontinued |
| `mm agents update <name>\|--all` | yes | Update them through the channel that installed them |
| `mm cloud` `[versions\|accounts]` | no | Versions of your cloud CLIs, and the account each one uses |
| `mm cloud update <name>\|--all` | yes | Update them through the channel that installed them |
| `mm agents fix <name>` / `mm cloud fix <name>` | yes | Run the command mm shows, such as moving to a new package |
| `mm storage` | no | Size of AI agent and developer folders |
| `mm explain` / `mm ask "…"` | no | Plain-language answers, on-device by default |
| `mm doctor` | no* | Verbose diagnostics (`brew doctor` is the only Homebrew diagnostic) |
| `mm security` | no | FileVault, SIP, Gatekeeper, firewall, automatic update policy, AI agent permissions, cloud keys |
| `mm logs` `[daily\|weekly\|--follow]` | no | Read `~/Library/Logs/mm/` |
| `mm config` | config file | Show / get / set / reset keys |
| `mm schedule` | launchd | Enable, disable, reload LaunchAgents |
| `mm menubar` | launchd | Build & load the macOS menu extra |
| `mm self-update` | install tree | Homebrew **or** git fast-forward, never both |
| `mm version` | no | Local version, plus a cached remote hint if one exists |

\* `mm doctor` does not change security settings, schedules, or packages.

Internal jobs used by launchd (not part of the public UX):

```bash
mm internal daily     # brew update + outdated report
mm internal weekly    # same, or mm upgrade if weekly_upgrade=true
```

Full reference: [docs/commands.md](docs/commands.md) · User guide: [docs/user-guide.md](docs/user-guide.md).

---

## Configuration

File: `~/.config/mm/config` (mode `600`). **Never sourced.** Only allow-listed keys are parsed. See [docs/configuration.md](docs/configuration.md).

```ini
daily_enabled=true
daily_hour=09
daily_minute=15
weekly_enabled=false
weekly_day=0
weekly_hour=10
weekly_minute=00
weekly_upgrade=false
upgrade_casks=false
cleanup=true
check_macos=true
check_battery=true
check_time_machine=true
check_thermal=true
disk_warning=80
disk_critical=90
time_machine_warning_days=3
check_agents=true
check_cloud=true
weekly_agents=false
ai_provider=local
menubar_right=true
language=system
```

```bash
mm config
mm config get weekly_upgrade
mm config set weekly_upgrade true
mm config reset weekly_upgrade
```

`weekly_day` is launchd’s weekday: `0` = Sunday.

---

## Scheduling

`mm` uses **launchd**, not cron. Agents are generated from templates in [`launchd/`](launchd/) and installed to `~/Library/LaunchAgents/`.

```bash
mm schedule enable daily
mm schedule enable weekly
mm schedule disable daily
mm schedule reload
mm schedule status
```

Daily checks refresh Homebrew metadata. Weekly **upgrades** stay off until:

```bash
mm config set weekly_upgrade true
mm schedule enable weekly
```

The same toggles are available from the menu extra under **Settings**.

---

## Let your AI agents use mm

[`skills/mm`](skills/mm/SKILL.md) teaches an agent to read `mm status --json` and to ask before changing anything. For Claude Code:

```bash
mkdir -p ~/.claude/skills && cp -R skills/mm ~/.claude/skills/
```

---

## Self-update

| Install | What `mm self-update` does |
| --- | --- |
| Homebrew | `brew update` + `brew upgrade mm` — never overwrites Cellar files itself |
| Git checkout | `git fetch` then `git pull --ff-only` if the tree is clean |
| Standalone copy | Refuses; from a clone run `make install` |

`mm version` does **not** hit the network. It mentions a newer version when the daily check has seen one (Homebrew and git installs).

---

## Development

```bash
make syntax
make lint     # ShellCheck
make test     # Bats, fully mocked — does not touch real Homebrew or LaunchAgents
make menubar  # Build the AppKit extra (macOS + swiftc + WebKit)
```

Read [CURSOR.md](CURSOR.md) before changing behavior. Architecture notes live in [docs/architecture.md](docs/architecture.md).

---

## Safety

- No implicit `sudo`
- No deleting `~/Documents`, caches, or Trash
- Local Time Machine snapshots are removed only if you turn that switch on
- No cask upgrades unless you ask
- No weekly upgrades unless you opt in
- Tests inject `brew`, `launchctl`, `tmutil`, `fdesetup`, … via `PATH`

If you find a way `mm` can destroy data or escalate privileges, see [SECURITY.md](SECURITY.md).

---

## License

[MIT](LICENSE) © 2026 Romain Perrin

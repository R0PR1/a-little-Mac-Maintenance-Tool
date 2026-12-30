# How mm works

`mm` is a small macOS health dashboard. It watches Homebrew drift, disk, battery, Time Machine, and a few security switches — without surprise upgrades, `sudo`, or deleting your files.

## The menu bar item

| Shape | Meaning |
| --- | --- |
| `mm` | All is well |
| `mm 2`, outlined | Two things to look at |
| `mm 3`, filled red | Action required, for example a nearly full disk |
| `mm`, underlined | A job is running |

Click it for the panel. The most serious problem comes first, and each one has a button that leads to its fix. Right-click to quit.

`mm` stays just left of Control Center. To place it yourself, turn off **Keep mm on the right** in Settings, then hold ⌘ and drag it.

## Language

The menu extra, its guide and AI answers follow the language of macOS. To pick English or French, open **Settings → Language**, or run `mm config set language fr`. The terminal output stays in English.

## AI agents

mm compares each installed agent with its latest version and warns when one is discontinued. Updates go through Homebrew, npm or the agent's own updater, whichever installed it. An agent that is running is skipped.

## Cloud CLIs

mm compares AWS, Azure, Google Cloud, GitHub, Terraform and other cloud tools with their latest version. When a plain update is not enough, it shows the command, and **Run…** launches it after you confirm. **Show** lists the account, tenant or profile each tool uses, and makes production stand out. mm reads these names when you ask, and never stores them or gives them to an AI.

## Ask mm

Apple's on-device model finds what your question is about, and mm answers with its own checks. Nothing leaves your Mac. For written answers, choose Claude or Codex in Settings: mm then shows the exact text and asks before sending it. mm never runs a command suggested by a model.

## Automation (launchd, not cron)

macOS schedules are LaunchAgents under `~/Library/LaunchAgents/`.

| Job | Default | What it does |
| --- | --- | --- |
| **Daily check** | on (09:15) | Read-only `brew update` + status log |
| **Weekly job** | off | Runs only if you enable it |
| **Weekly package updates** | **off** | The weekly run may call `mm upgrade` |
| **Weekly agent updates** | **off** | The weekly run may call `mm agents update --all` |

Weekly upgrades stay off until you opt in. Cask upgrades stay off unless you pass `--casks` or set `upgrade_casks=true`.

In the app: **Settings → Automation**.

In Settings → Automation, local Time Machine cleanup is off by default. Enabling it can immediately remove all local restore points on the startup disk if less than 100 GB is free. It checks only while mm is open. The same switch stops future attempts. Check the result there.

From the terminal:

```bash
mm schedule enable daily
mm schedule enable weekly
mm config set weekly_upgrade true   # opt-in; still needs weekly job enabled
mm schedule status
```

## Safety promises

- No implicit `sudo`
- No deleting user files or caches
- Local Time Machine snapshots are removed only if you turn that switch on
- `mm` / `mm status` / `mm doctor` / `mm security` / `mm logs` / `mm version` are read-only
- Package upgrades only via `mm upgrade` or the weekly opt-in
- Cloud CLI updates only via `mm cloud update` or `mm cloud fix`
- Agent updates only via `mm agents update` or their own weekly opt-in

## Config and logs

| Path | Role |
| --- | --- |
| `~/.config/mm/config` | Settings (never `source`d) |
| `~/Library/Logs/mm/` | Daily / weekly / menu-extra logs |
| `~/Library/Caches/mm/last-status.json` | Last menu snapshot |

```bash
mm config
mm config set daily_hour 8
mm logs
mm logs --follow
```

## Install tips

```bash
make reinstall
mm menubar disable && mm menubar enable   # rebuild the menu extra after upgrades
```

Homebrew tap of this repo:

```bash
brew tap r0pr1/mm https://github.com/R0PR1/a-little-Mac-Maintenance-Tool
brew install r0pr1/mm/mm
```

More detail: [commands.md](commands.md), [configuration.md](configuration.md), [homebrew.md](homebrew.md).

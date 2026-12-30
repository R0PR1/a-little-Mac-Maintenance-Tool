# Changelog

## 0.3.0

- `mm cloud` for AWS, Azure, Google Cloud, GitHub, GitLab, Terraform, kubectl, Docker, Vercel, Netlify, Cloudflare, Supabase, Firebase, Fly.io and Stripe: versions, updates, and what to do when mm cannot update a tool itself
- `mm cloud accounts` shows the account, tenant or profile each cloud CLI uses, and makes production stand out. These names are never cached, logged or given to an AI
- `mm security` flags permanent AWS keys in plain text and login files that other accounts of the Mac can read
- `mm agents fix` and `mm cloud fix` run the Homebrew or npm command that mm shows, and the menu extra has a **Run…** button next to it
- **Cloud** page in the menu extra, with accounts hidden until you ask
- The guide in the menu extra follows the look of the app, in light and dark, and is available in French
- Choose English or French in Settings, or with `mm config set language`. By default mm follows macOS
- Opt-in switch in the menu extra to remove local Time Machine snapshots when less than 100 GB is free. It is off by default, and external backups are untouched
- Fixed: one package from an untrusted Homebrew tap hid the latest version of all the others
- Fixed: `mm agents update` started an agent that has no updater instead of saying so

## 0.2.1

- Fixed: `mm agents update` did not notice that Hermes was running, and could update it while in use

## 0.2.0

- New menu bar panel and single window, in English and French, with the item kept next to Control Center (`menubar_right`)
- `mm agents` and `mm agents update` for Claude Code, Codex, Gemini CLI, Cursor Agent, Antigravity, Hermes and Ollama; weekly updates are opt-in (`weekly_agents`)
- `mm storage`, `mm explain` and `mm ask`, on-device by default, with Claude or Codex as an opt-in
- `mm security` flags AI agents set to act without approval; `skills/mm` teaches agents to use mm safely
- Fixed: disk usage was read from the system volume and stayed low on a full disk
- Fixed: `mm status` blocked for 30 seconds when a Time Machine NAS was out of reach, and old backups looked healthy
- Fixed: memory pressure and macOS update policy always showed as unavailable
- Fixed: a failed `brew update` or `brew upgrade` exited 0, and two jobs could run at once
- Fixed: `mm version` could never announce a newer version, and `mm status` could trigger `brew update`
- Menu UX: amber **Needs attention** lines, automation summary, dashboard, settings, guide and job output inside the app (no Terminal or browser)
- **How mm works** opens the bundled guide in an in-app WebKit window
- Status JSON includes a `settings` block for the menu extra
- Follow symlinks and install a real launcher so `~/.local/bin/mm` finds `lib/mm`
- `make install`, `make uninstall`, `make reinstall`, and `make link` with `PREFIX`
- `mm status --json` snapshot for the menu extra, plus a run lock while jobs execute
- macOS menu extra (`mm menubar enable`) with healthy / attention / running pips
- Menu extra **Run check now** no longer deadlocks on `brew update` pipe output
- Menu extra no longer deadlocks on `status --json` pipe output (was stuck on “waiting for first check”)
- Menu extra decodes disk JSON (`percent`/`free`) instead of requiring a missing `detail` field
- Menu extra lists clear **Needs attention** lines (Time Machine, FileVault, Casks, …)
- Compact security lines are recorded in the JSON snapshot
- Homebrew tap of this repo (`Formula/mm.rb`)

## 0.1.0

- `mm` / `mm status` dashboard with automation, Homebrew, system, and security
- `mm update` refreshes Homebrew metadata without upgrading
- `mm upgrade` upgrades formulae; casks require `--casks` or config
- `mm doctor`, `mm security`, `mm logs`, `mm config`, `mm schedule`, `mm self-update`
- launchd daily/weekly agents generated from templates
- weekly upgrades and cask upgrades disabled by default
- Bats coverage with PATH-injected mocks
- ShellCheck-clean Bash, MIT license

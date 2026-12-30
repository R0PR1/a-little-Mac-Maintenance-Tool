---
name: mm
description: Check the health of this Mac with the mm CLI. Use when the user asks why their Mac is slow or full, whether backups, disk encryption or updates are fine, or which Homebrew packages and AI coding agents (Claude Code, Codex, Cursor, Antigravity, Hermes, Ollama) need updating.
---

# mm

`mm` reports on this Mac. Start with the snapshot, which changes nothing:

```bash
mm status --json
```

- `checks[]`: every check, with `state` (`ok`, `warn`, `error`, `disabled`) and `detail`.
- `homebrew.formulae`, `homebrew.casks`: names of outdated packages.
- `agents.items[]`: installed AI agents, from the last `mm agents` run (`checked_at`).
- `cloud.items[]`: installed cloud CLIs, from the last `mm cloud versions` run.
- `storage.items[]`: folder sizes in KB, from the last `mm storage` run.

Exit code 1 means something needs attention and 2 means action is required. Neither is a failure of the command.

Other read-only commands: `mm agents` and `mm cloud versions` (about 5 seconds each), `mm storage` (up to a minute), `mm security`, `mm doctor`.

## Rules

- `mm update` only refreshes Homebrew metadata. `mm upgrade`, `mm agents update`, `mm cloud update`, `mm agents fix`, `mm cloud fix`, `mm schedule` and `mm config set` change the Mac: ask the user before running any of them.
- `mm cloud` and `mm cloud accounts` print account names that can reveal clients. Run them only if the user asks which account is in use.
- Do not use `mm agents update --force`. It can replace an agent that is working, including you.
- `mm` never deletes files. Do not delete anything `mm storage` lists without the user's explicit agreement.

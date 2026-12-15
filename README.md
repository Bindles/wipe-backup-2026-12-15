# Pre-wipe backup — 2026-12-15

Private backup of work on Nicholas's PC before the wipe on 2026-12-15.

## What is here

- [PROJECT-MAP.md](PROJECT-MAP.md) — inventory of every local project on the PC (paths, Git remotes, uncommitted files, restore targets and backup gaps). Read this before restoring.
- `fictory-docs/` — the five uncommitted docs from the fictory clone:
  - `gist-handoff.md`
  - `hotreload-handoff.md`
  - `iron-boundary-bench.patch`
  - `reload-benchmark-plan.md`
  - `iron-hotreload-performance-proposals.md` (kept out of the fictory repo as instructed earlier; preserved here)
- `strata-workspace/` — the contents of `Documents/Strata/Workspace`, minus heavy build/third-party folders:
  - Included: `iron-hotreload-optimizations.md`, `iron-hotreload-optimizations-part2.md`, `ZapShell/`, `playground/`, `syntax-maps/` (scripts, grammars, `langs.tgz`), `pzz.ps1`, `engine.ps1`, `lib/`, `data/`, BDO specs, `llm-free-optimizations.md`, test scripts, and a copy of `rails-ports/rack-attack` source (without `target/` or `.git/`).
  - Left out: `rails-ports/rack-attack/target/` (build output), `syntax-maps/node_modules/` and `syntax-maps/grammars-shiki/` (third-party npm packages). Reinstall those with npm if needed.
- `space-scan/` — the PowerShell scripts and report from the local project `f0234ad3-d711-4563-9c87-56f28b42dc5d` (not in git before this backup).
- `design/tiny-iron/` — recovered docs from the Freebuff chats that existed only in prose: Tiny Iron doctrine, task board, batteries plan, conformance plan, `auth.v2` session envelope spec (AUTH-01), and the Go parity plan (GSC-00..GSC-30). Start with `README.md` there.
- `secrets/` — encrypted secrets bundle plus restore notes. **The passphrase is not in this repo**; it was sent in the Freebuff chat on 2026-12-15. See `secrets/README.md`.

## Also saved in git

- **`Bindles/rack-attack`** (private repo): full local history pushed. `main` is at `05c3217` ("feat: rack-attack v0.1.0 - Rack::Attack / ThrottleRequests port"). Change visibility to public when ready.
- **`Bindles/fictory`** (branch `docs/hotreload-handoff`): commits `gist-handoff.md`, `hotreload-handoff.md`, `iron-boundary-bench.patch`, and `reload-benchmark-plan.md`. `iron-hotreload-performance-proposals.md` is in this private backup only.
- **`Bindles/spaceclean`**: verified clean and already on GitHub at `5ce07f2`; nothing local was lost.
- **fictory `main`**: the tracked tree was clean and only behind `origin/main`; no local commits were at risk.

## Secrets

- Only the encrypted file is in git. Plaintext secrets were never committed.
- Plaintext staging and the passphrase file existed only under the system temp folder during the backup.
- Restore steps and the list of files are in `secrets/README.md`.
- The bundle includes the SSH keys, `~/.gitconfig`, and the Freebuff desktop auth state files.

## Restore checklist

1. Clone this repo (private; sign in to GitHub as `Bindles`).
2. Restore secrets using `secrets/README.md` and the passphrase from the Freebuff chat.
3. Copy `strata-workspace/*` back to `Documents/Strata/Workspace`.
4. Copy `fictory-docs/*` back to the fictory clone, or pull the `docs/hotreload-handoff` branch.
5. Clone `Bindles/rack-attack` and `Bindles/spaceclean`.
6. Read `design/tiny-iron/README.md` and continue the Tiny Iron plan from `KANBAN.md`.
7. Rotate the SSH keys if you do not trust the old ones, and remove the old deploy keys from GitHub.

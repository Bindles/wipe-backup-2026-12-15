# Local project map — 3060 PC — 2026-12-15

Snapshot made before the Windows wipe and Omarchy install. Paths are Windows paths. Suggested restore targets are under `~/projects/` on Omarchy, matching `OMARCHY-PLAN.md`.

Scope: Freebuff local and cloud project folders, all Git repos found under `C:\Users\B1NDL`, `C:\Project` and `C:\Strata`, the Strata workspaces, and other local code/work folders.

- **Uncommitted files** = files reported by `git status --porcelain --untracked-files=all` (modified tracked files and untracked files). Ignored local-only files are listed separately because they are not in Git either.
- **Non-Git folders** have no commits, so every project file in them is local-only.

## Key facts

- **4 Git repos, all pushed:** 3 public (`spaceclean`, `omarchy-handoff`, `fictory`) and 1 private (`rack-attack`). No unpushed commits on any local branch.
- **1 untracked Git file:** `iron-hotreload-performance-proposals.md` in `fictory` (90,932 bytes). A copy is in `fictory-docs/` in this repo.
- **Non-Git projects with files:** `space-scan` (10 files), `Documents\Strata\Workspace` (98 non-Git files plus the nested `rack-attack` repo; 109 files listed in total), `C:\Strata\Precise` (17 files), `C:\Strata\butts` (1 file), `keyless-main` (13 files), and the Codex installer work folder (3 files).
- **All project source is backed up:** all non-Git project files are in this repo, except the 113 MB `Strata-setup.exe` installer. See section 5 for the full backup status.

## 1. Git projects

### spaceclean

- **Path:** `C:\Users\B1NDL\.config\freebuff-desktop\local-projects\11a93180-19fb-4e4c-8233-d08ab04aed6e`
- **Git remote:** `origin` = `https://github.com/Bindles/spaceclean.git` (public)
- **Branch / commit:** `main` at `5ce07f2` ("Restore the full README and link the website"). Remote `main` is also `5ce07f2`. No upstream is configured, but there are no unpushed commits.
- **Uncommitted files:** none (`git status --porcelain` is empty).
- **Ignored local-only files:** `.freebuff/`, `target/`.
- **Restore:** `git clone https://github.com/Bindles/spaceclean.git ~/projects/spaceclean`

### omarchy-handoff

- **Path:** `C:\Users\B1NDL\.config\freebuff-desktop\local-projects\3ed83190-4dee-400e-abe9-212f80b2f774`
- **Git remote:** `origin` = `https://github.com/Bindles/omarchy-handoff.git` (public)
- **Branch / commit:** `main` at `b6971e2` ("Audit fixes: Windows 11, always-on LUKS facts, backup scope, TPM and UFW notes"). Tracks `origin/main`; clean and up to date.
- **Uncommitted files:** none.
- **Ignored local-only files:** `.cloud-attachments/` (2 `.webp` images: `64c287124ecc7e6d5a2afdfdd66a55c13c8be7350f57e3d9190fef216d2ffe7d.webp` and `f78507e3fbb37c98b653f0f70fd0e0652d0fe5453ac9f33eef37a57829a9aa7f.webp`; copies in `omarchy-attachments/` here), `.freebuff/`.
- **Restore:** `git clone https://github.com/Bindles/omarchy-handoff.git ~/projects/omarchy-handoff` (or `~/handoff` as its plan says).

### fictory

- **Path:** `C:\Users\B1NDL\.config\freebuff-desktop\local-projects\8db14d56-ce0c-422d-9a61-9b442d9c2343`
- **Git remote:** `origin` = `git@github.com:Bindles/fictory.git` (public; HTTPS: `https://github.com/Bindles/fictory.git`)
- **Branch / commit:** `docs/hotreload-handoff` at `a24949f` ("Save hot reload handoff docs and bench patch"). Tracks `origin/docs/hotreload-handoff`; tracked tree clean and up to date. Local `main` at `f3f305b` is behind `origin/main` (`1459067`) by 2 commits; no local-only commits.
- **Uncommitted files:** `iron-hotreload-performance-proposals.md` (untracked, 90,932 bytes; kept out of the fictory repo as instructed earlier; copy in `fictory-docs/` here).
- **Ignored local-only files:** `.freebuff/`, `target/`.
- **Restore:** `git clone --branch docs/hotreload-handoff https://github.com/Bindles/fictory.git ~/projects/fictory`, then copy `fictory-docs/iron-hotreload-performance-proposals.md` into the clone.

### rack-attack

- **Path:** `C:\Users\B1NDL\Documents\Strata\Workspace\rails-ports\rack-attack`
- **Git remote:** `origin` = `git@github.com:Bindles/rack-attack.git` (private; HTTPS: `https://github.com/Bindles/rack-attack.git`)
- **Branch / commit:** `main` at `05c3217` ("feat: rack-attack v0.1.0 - Rack::Attack / ThrottleRequests port"). Tracks `origin/main`; clean and up to date; remote `main` is the same commit.
- **Uncommitted files:** none (`git status --porcelain` is empty).
- **Ignored local-only files:** `Cargo.lock` (present; also copied in `strata-workspace/` here) and `target/`.
- **Restore:** `git clone https://github.com/Bindles/rack-attack.git ~/projects/rack-attack` (sign in to GitHub as `Bindles`; the repo is private). Source copy is also in `strata-workspace/rails-ports/rack-attack/`, without `.git`.

## 2. Non-Git projects and workspaces

### space-scan (Freebuff local project)

- **Path:** `C:\Users\B1NDL\.config\freebuff-desktop\local-projects\f0234ad3-d711-4563-9c87-56f28b42dc5d`
- **Git remote:** none — not a Git repo.
- **Uncommitted files:** all 10 project files are local-only:
  - `apps-check.ps1` (997 B)
  - `find-lock.ps1` (2,613 B)
  - `license-check.ps1` (1,019 B)
  - `run-usb-write.ps1` (393 B)
  - `space-admin.ps1` (847 B)
  - `space-detail.ps1` (3,053 B)
  - `space-report.txt` (11,286 B)
  - `space-scan.ps1` (3,292 B)
  - `usb-write.log` (2,064 B at capture; may change during an active USB write)
  - `write-usb.ps1` (7,019 B)
- **Tool metadata (ignored, not project source):** `.freebuff/`
- **Backup:** all 10 files are copied to `space-scan/` in this repo (the earlier 6-file snapshot was replaced with the current files, including the newer `space-report.txt` and 4 new files).
- **Restore:** copy `space-scan/*` from this repo to `~/projects/space-scan`.

### Strata Workspace

- **Path:** `C:\Users\B1NDL\Documents\Strata\Workspace`
- **Git remote:** none at the root. Nested repo `rails-ports\rack-attack` is listed above.
- **Uncommitted files:** all 98 non-Git project files are local-only. The nested `rack-attack` repo has no uncommitted files (only ignored `Cargo.lock` and `target/`). `syntax-maps\node_modules\` and `syntax-maps\grammars-shiki\` hold 3,636 third-party files, not listed or backed up. Full 109-file project list in Appendix A.

| Part | Kind | Files | Notes |
|---|---|---|---|
| Root files, `data\`, `lib\` | non-Git | 12 | Strata/BDO tooling, specs and notes |
| `ZapShell\` | non-Git | 16 | PowerShell shell engine and plugin contract |
| `playground\` | non-Git | 43 | Ruby playground app |
| `syntax-maps\` | non-Git | 27 | Scripts and grammars; `node_modules\` and `grammars-shiki\` are third-party (3,636 files) and not listed |
| `rails-ports\rack-attack\` | Git repo | 11 | 10 tracked files + ignored `Cargo.lock`; see Git section |

- **Backup:** `strata-workspace/` in this repo contains all 109 listed files (source copy; no `.git` history; excludes `rack-attack\target\`, `syntax-maps\node_modules\` and `syntax-maps\grammars-shiki\`).
- **Restore:** copy `strata-workspace/*` to `~/projects/strata-workspace` (or a Linux equivalent of `Documents/Strata/Workspace`). Clone `rack-attack` separately to get its Git history. Reinstall npm dependencies for `syntax-maps` if needed.

### Precise

- **Path:** `C:\Strata\Precise`
- **Git remote:** none — not a Git repo.
- **Uncommitted files:** all 17 files are local-only (list in Appendix B).
- **Backup:** all 17 files are copied to `precise/` in this repo.
- **Restore:** copy `precise/*` from this repo to `~/projects/precise`.

### butts

- **Path:** `C:\Strata\butts`
- **Git remote:** none — not a Git repo.
- **Uncommitted files:** `bdo-loot-tracking-research.md` (15,611 B); only file in the folder.
- **Backup:** copied to `butts/bdo-loot-tracking-research.md` in this repo.
- **Restore:** copy `butts/bdo-loot-tracking-research.md` from this repo to `~/projects/butts/`.

### keyless

- **Path:** `C:\Users\B1NDL\Downloads\keyless-main\keyless-main`
- **Git remote:** none — no `.git` folder. Extracted archive; source archives are in `C:\Users\B1NDL\Downloads\keyless-main.zip` and `keyless-main (1).zip`.
- **Uncommitted files:** all 13 files are local-only (list in Appendix C).
- **Backup:** all 13 files are copied to `keyless/` in this repo.
- **Restore:** copy `keyless/*` from this repo to `~/projects/keyless`.

### Codex Strata installer work folder

- **Path:** `C:\Users\B1NDL\Documents\Codex\2026-11-12\can\work`
- **Git remote:** none — not a Git repo.
- **Uncommitted files:** all 3 files are local-only:
  - `install-strata.ps1` (12,124 B)
  - `strata-feed.json` (15,935 B)
  - `Strata-setup.exe` (113,296,921 B; installer)
- **Backup:** `install-strata.ps1` and `strata-feed.json` are copied to `codex-strata-work/` in this repo. `Strata-setup.exe` is not copied: it is 113 MB, over GitHub's 100 MB file limit, and the Omarchy plan excludes installers.
- **Restore:** optional; copy `codex-strata-work/*` from this repo to `~/projects/strata-installer-work` if still wanted.

### Workspace folders with no files

These exist but have no files to restore and no Git remote:

- `C:\Strata\[workspace]\Jamie`
- `C:\Project\X` (contains only the empty `ironruby\` folder)
- `C:\Project\X\ironruby` (listed in `C:\Users\B1NDL\.strata\data\chat-folders.json`, but empty)
- `C:\Project\Coding\RustLearn\playground`

## 3. Freebuff cloud projects (local shells only)

Base: `C:\Users\B1NDL\.config\freebuff-desktop\cloud-projects\`

Each of these 5 folders contains only `.freebuff\.gitignore` and `.freebuff\project-id`. There are no local source files and no Git remote; the project content stays in Freebuff cloud. No restore action from this PC.

- `363850f36f7f602cc7b4c7507ec7af2f0c7248f0cdbdb786004ebabbcb71327f`
- `9f937f24729982e5c3eb71056f7113807b7bf881211540efae627aeb169f529b`
- `a0f6fa7abc24489f3e5f0d0309ceceedd37208c38b9311e1489fc5d7b15b35a0`
- `b685bac19e99e8973aae9ad977f24e3999e9bc5d1d43ac91978897ed6c98747d`
- `ea2a6b9db05cd6cc8c5dea7a33c770444cb7117ae554ae0e39847640d43a26a2`

## 4. Not counted as projects

- Installed Strata app/runtime: `C:\Strata\control`, `C:\Strata\harness`, `C:\Strata\host`, `C:\Strata\node` (no `.git`; excluded by `OMARCHY-PLAN.md`).
- Model weights and data: `C:\Strata\Models` (2 GGUF files, about 37 GB), `C:\Users\B1NDL\Documents\Strata\Models`, `C:\Users\B1NDL\Documents\Strata\packs`, `dflash2`, `mtp`, `conversation-spill` (excluded by `OMARCHY-PLAN.md`); `C:\Users\B1NDL\Models` is empty.
- Freebuff internal store: `C:\Users\B1NDL\.config\freebuff-desktop\projects\` (chat databases and `project.json` files, not project source).
- Tools and downloads: `C:\Users\B1NDL\Tools\MinGit`, installers, the Omarchy ISO, and the `keyless-main` zip archives in `Downloads\`.

## 5. Backup status and exclusions

1. `space-scan/` now has all 10 current files, including the newer `space-report.txt` and the 4 new files.
2. `precise/`, `butts/`, `keyless/`, `codex-strata-work/` and `omarchy-attachments/` are in this repo.
3. All 4 Git repos are pushed. `fictory`'s untracked proposals file is in `fictory-docs/`.
4. `strata-workspace/` holds all 109 Workspace files, but not the `rack-attack` `.git` history; clone `Bindles/rack-attack` for that.
5. Not copied (on purpose): `Strata-setup.exe` (113 MB installer; over GitHub's 100 MB file limit and excluded by `OMARCHY-PLAN.md`), `target/` build folders, `syntax-maps\node_modules\` and `grammars-shiki\` (third-party packages), `.freebuff\` tool metadata, model weights, the Omarchy ISO, other installers, and the duplicate `keyless-main` zip archives. `rack-attack\Cargo.lock` is in `strata-workspace/`.

## Appendix A — `Documents\Strata\Workspace` files (109)

Root and shared (12):

```text
bdo-crafting-tool-spec.md
bdolytics-cooking-design-flaws.md
data/recipes.sample.json
engine.ps1
iron-hotreload-optimizations-part2.md
iron-hotreload-optimizations.md
lib/strata_scoring.rb
llm-free-optimizations.md
pzz.ps1
test_pzz.ps1
testlib.dll
validate_pzz.ps1
```

`ZapShell/` (16):

```text
ZapShell/docs/plugin-contract.md
ZapShell/engine/api.ps1
ZapShell/engine/boot.ps1
ZapShell/engine/cache.ps1
ZapShell/engine/cli.ps1
ZapShell/engine/completion.ps1
ZapShell/engine/config.ps1
ZapShell/engine/core.ps1
ZapShell/engine/fuzzy.ps1
ZapShell/engine/history.ps1
ZapShell/engine/keybindings.ps1
ZapShell/engine/loader.ps1
ZapShell/engine/manifest.ps1
ZapShell/engine/perf.ps1
ZapShell/engine/prompt.ps1
ZapShell/engine/tui.ps1
```

`playground/` (43):

```text
playground/.env.example
playground/Gemfile
playground/Rakefile
playground/app/channels/application_cable/channel.rb
playground/app/channels/application_cable/connection.rb
playground/app/channels/repl_channel.rb
playground/app/controllers/application_controller.rb
playground/app/controllers/docs_controller.rb
playground/app/controllers/health_controller.rb
playground/app/controllers/runs_controller.rb
playground/app/controllers/sessions_controller.rb
playground/app/controllers/snippets_controller.rb
playground/app/models/application_record.rb
playground/app/models/run.rb
playground/app/models/snippet.rb
playground/app/models/user.rb
playground/app/services/rate_limiter.rb
playground/app/services/repl_session.rb
playground/bin/boot.rb
playground/bin/rails
playground/bin/sandbox-run
playground/config.ru
playground/config/application.rb
playground/config/boot.rb
playground/config/cable.yml
playground/config/database.yml
playground/config/environment.rb
playground/config/environments/development.rb
playground/config/environments/production.rb
playground/config/environments/test.rb
playground/config/routes.rb
playground/db/docs/cpp.json
playground/db/docs/ruby.json
playground/db/migrate/20240101000000_create_users.rb
playground/db/migrate/20240101000001_create_runs.rb
playground/db/migrate/20240101000002_create_snippets.rb
playground/db/migrate/20240101000003_add_auth_token_to_users.rb
playground/db/migrate/20240101000004_add_public_to_snippets.rb
playground/db/migrate/20240101000005_add_duration_ms_to_runs.rb
playground/lib/repl_worker.rb
playground/public/app.js
playground/public/index.html
playground/public/styles.css
```

`syntax-maps/` (27; excludes `node_modules/` and `grammars-shiki/`):

```text
syntax-maps/contrast.js
syntax-maps/corpus.js
syntax-maps/fixtures.js
syntax-maps/grammar.js
syntax-maps/grammars/CSS.plist
syntax-maps/grammars/HTML.plist
syntax-maps/grammars/JSON.tmLanguage
syntax-maps/grammars/JavaScript.plist
syntax-maps/grammars/Markdown.tmLanguage
syntax-maps/grammars/Python.tmLanguage
syntax-maps/grammars/SQL.plist
syntax-maps/grammars/Shell-Unix-Bash.tmLanguage
syntax-maps/grammars/YAML.tmLanguage
syntax-maps/grammars/ruby.plist
syntax-maps/inspect-scopes.js
syntax-maps/langs.tgz
syntax-maps/map.js
syntax-maps/measure-hues.js
syntax-maps/palette.js
syntax-maps/probe.mjs
syntax-maps/resolve.js
syntax-maps/roundtrip-check.js
syntax-maps/separation.js
syntax-maps/theme.js
syntax-maps/tools/install-deps.ps1
syntax-maps/tune.js
syntax-maps/verify.js
```

`rails-ports/rack-attack/` (11 files; `Cargo.lock` is ignored by Git):

```text
rails-ports/rack-attack/.github/workflows/ci.yml
rails-ports/rack-attack/.gitignore
rails-ports/rack-attack/Cargo.lock
rails-ports/rack-attack/Cargo.toml
rails-ports/rack-attack/LICENSE
rails-ports/rack-attack/README.md
rails-ports/rack-attack/src/lib.rs
rails-ports/rack-attack/src/memory.rs
rails-ports/rack-attack/src/middleware.rs
rails-ports/rack-attack/src/sql.rs
rails-ports/rack-attack/tests/middleware.rs
```

## Appendix B — `C:\Strata\Precise` files (17)

```text
TRAINING_PLAN.md
complexity_reference.md
contest_log.md
contest_protocol.md
contest_sets.md
diagnostic.md
error_log.md
placement_data.md
problem_decks.md
progress_tracker.md
samples/sample_contest_log.md
samples/sample_error_log.md
samples/sample_solved_log.json
scripts/contest_tracker.ps1
scripts/spaced_rep.ps1
scripts/sunday_review.ps1
scripts/weekly_review.ps1
```

## Appendix C — `keyless-main` files (13)

```text
.gitignore
Cargo.lock
Cargo.toml
PRODUCT_PLAN.md
README.md
TESTING.md
downloads/keyless-windows-x64.exe
setup.ps1
src/bridge.rs
src/main.rs
src/protocol.rs
src/router.rs
src/windows.rs
```

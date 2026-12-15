# Tiny Iron kanban board — recovered task board

**Status:** recovered from the 2026-12-15 Freebuff chats before the PC wipe. The summary preserved the existing card ranges, the new card IDs and the known gaps, but not every original card title. Known titles below are cross-checked against the later public `Bindles/iron/KANBAN.md` (main `579de68`, 2026-12-14) where the IDs match; the remaining ranges are kept intact without inventing titles.

**Method:** break the work into kanban cards and run them in parallel with the `Bindles/skills` `parallel-delivery/SKILL.md` skill. The repo URL `github.com/bindles/skill` is a 404; the real repo is `Bindles/skills`.

## Delivery rules

1. **One owner per file.** A card names the files it may write. No two cards in one wave own the same file or overlapping glob.
2. **Contracts first.** A seam that two cards touch is written before the fan-out, by the integrator.
3. **Narrow checks per card.** A card runs the smallest command that proves its own work; the full gate runs once after integration.
4. **Waves of at most six.** Cards in a wave start together, then the integrator reviews and runs the combined check.
5. **A claim is not a result.** Report the command and the exit code; `compiles`, `runs` and `observed working` are different levels.
6. **No gap is hidden.** Every known gap gets a card or a row in the gap table.

## Existing cards (recovered ranges)

| IDs | Known titles / scope |
|---|---|
| I-00..03 | Infrastructure setup. I-03 is the conformance catalog and fixture. Titles for I-00..02 were not preserved. |
| I-10..13 | I-10 Undo generator and marker (`destroy`, `--pretend`, generated-file marker); I-11 Derived `has_many_through` association; I-12 Conformance core runner; I-13 Fixture shell. |
| I-20..22 | I-20 G2 references wiring (`belongs_to` and select in generated scaffold); I-21 Iron host conformance; I-22 Fixture end to end. |
| V-01..05 | Trace track: V-01 trace format crate; V-02 iron emits the trace; V-03 dev trace endpoint; V-04 static viewer; V-05 `iron trace` CLI. |
| P-01..06 | Host adapters: audit, flags, tenancy, webhooks, media, jobs conformance. |
| AX-00..05 | Axum kit: repo and contract; form and query decoder; HTTP error type; session and CSRF; request id and tracing; request test helpers. |
| LV-00+ | Laravel Rust track: verify gaps; console/REPL; generators and migrations; factories and seeds; file storage; i18n; scheduler; outbound webhooks; split after recon. |
| RC-01/02 | Rails compatibility count: RC-01 Lobsters; RC-02 Discourse. Boot unchanged, list routes, hit each GET, record the count. |
| GO-00..03 | Go conformance runner; Go core; one battery in Go; trace events in Go. |
| GO-AUTH-01 | Later public-board gate for scoped auth in Go; equivalent to the GSC plan in `GO-PARITY.md`. |

Older card titles that were not kept in the session summary remain unexpanded; recover them from the full chat history if exact wording matters. This board keeps the original IDs and ranges.

## New cards from the chats

### Documentation at the iron repo root

| Card | Deliverable | Status at wipe |
|---|---|---|
| TINY-DOCS | Write `SUBDOCTRINE.md`, `BATTERIES.md`, `CONFORMANCE.md`, `KANBAN.md` and the auth design at the iron repo root. | Full public versions now exist in `Bindles/iron` main `579de68`; the chat-recovered copies are in this backup repo. |
| AUTH-SCOPES | AUTH-01 scope model and mounts design (`AUTH_SCOPES.md`). | Public design exists in `Bindles/iron/AUTH_SCOPES.md`; the versioned `auth.v2` envelope and U/T test IDs are in `auth-v2-session-envelope.md`. |

### AUTH-01 — Rust `auth.v2` session envelope: C-01..C-06

The chat plan split Rust AUTH-01 into **C-01..C-06**. The breakdown below is restated from the recorded decisions; C-02 must land before adapter work.

| ID | Card | Depends | Done when |
|---|---|---|---|
| C-01 | Scope config and registry | — | `scope`, `table_prefix`, per-scope cookie names and `AuthRegistry` exist; default `user` keeps current behavior; duplicate names/prefixes fail at startup. |
| C-02 | `auth.v2` envelope core | C-01 | One-key JSON envelope with version and scopes; parse/write helpers; legacy flat keys read as `user`; malformed/unsupported fails closed; unit tests U1–U17 pass. |
| C-03 | Adapter bridge | C-02 | Axum/Actix sign-in, rotation, sign-out and CSRF touch one scope only; other scopes survive; cookies are per scope; integration T1–T10 pass. |
| C-04 | Schema, migration and generator | C-01 | Per-scope four-table schema with prefixed indexes on SQLite and Postgres; one idempotent migration per scope; `iron g auth <Scope>` wires mount, mailer and view path. |
| C-05 | Isolation tests and shared vectors | C-02, C-03, C-04 | Isolation cases pass; `auth.scopes` vectors added to both `conformance/vectors.json` copies and pass in Rust; Go stays tracked by GSC cards until it passes. |
| C-06 | Docs and reference app | C-03, C-04, C-05 | Auth manual and examples updated; `examples/reference` has a second scope; feature table says `iron: pass, go: absent` until Go parity lands. |

**ID note:** in this chat plan, C-01..C-06 are AUTH-01 subcards. The later public `Bindles/iron/KANBAN.md` reuses C-01..C-07 for the doctrine/batteries/conformance documents. Keep the two numbering schemes separate when merging.

### Go parity — GSC-00..GSC-30

The full card plan is in [`GO-PARITY.md`](GO-PARITY.md). It covers the Go `auth.v2` envelope, scope isolation, defaults alignment and conformance, plus the open Go TOTP replay gap.

| Phase | Cards | Focus |
|---|---|---|
| Baseline and contract | GSC-00..GSC-03 | Baseline report, scope config types, shared `auth.scopes` vectors, defaults alignment |
| Envelope and session | GSC-04..GSC-10 | Envelope codec, legacy migration, scoped session helpers, rotation, sign-out, cookies/prefixes, per-scope CSRF |
| Scope operations and storage | GSC-11..GSC-19 | Registry, scoped stores/tables, sign-in/resume, API tokens, TOTP challenges, recovery mail, Google OAuth, account edits, remember-token isolation |
| Conformance and release | GSC-20..GSC-30 | Shared vectors green, docs, cross-scope security sweep, fuzzing, throttles, shared session seam, TOTP replay, benchmarks, upgrade tests, cross-repo sync, release close-out |

### Other new cards

| Card | Scope | Done when |
|---|---|---|
| B-01 | i18n contract and crate; first battery because auth mail depends on it. | Catalog lookups, interpolation, plural rules and fallback have tests; `t()` uses the crate. |
| AUTH-11 | Auth mail templates and i18n. | HTML and text parts, translated strings, scope-aware links. |
| CONFORMANCE-AUTH | Add `auth.scopes` vectors to both copies of `conformance/vectors.json` first; make them fail in both ports before implementation. | Both runners load the same file (drift check passes) and fail until AUTH-01/GSC land. |
| H-01 | Lower the dev reload poll from 250 ms to 40 ms. | Save-to-detect p50 ≤ 40 ms on `examples/reference`; old generation keeps serving. |
| H-02 | Reload budget measurement. | 40 / 200 / 10 / 20 ms = 270 ms measured and published on `examples/reference` with machine and commit. |

## Known gaps

| ID | Gap | Card / owner |
|---|---|---|
| G1 | ORM has no `destroy`, no `--pretend`, no generated-file marker. | I-10 |
| G2 | ORM has no `belongs_to` derive/select wiring in generated scaffolds. | I-20 |
| A11 | ORM has no derived `has_many_through`. | I-11 |
| JOBS | `iron-jobs` has no scheduler. | B-02 |
| STORAGE | `iron-storage` has no S3 backend. | ST-01 |
| SEEDS | No `seeds` command. | B-04 |
| AUTH-SCOPE | Go auth has no scopes; `auth.scopes` stays reference until Go passes. | GSC-00..GSC-30 / GO-AUTH-01 |
| SIGN-OUT | Go `SignOut` destroys the whole session and revokes account remember tokens; this is a scope-wipe risk under `auth.v2`. | GSC-08 |
| PASS-LEN | Go `MinPasswordLength` default is 12; Rust is 15 (max 128 matches). | GSC-03 |
| TOTP-REPLAY | Go accepts a TOTP code more than once within its window; open gap in `Bindles/ironauth/PARITY.md`. | GSC-26 |
| SESSION-STORE | Go ships only an in-memory `SessionStore`; shared cross-process store seam is not shipped. | GSC-25 |

Defaults checked on 2026-12-15 against `Bindles/ironauth` main `00e0ee1`: timeout 30 minutes, remember 30 days, max attempts 5, max password length 128, TOTP period 30s/skew 1/6 digits/10 recovery codes/5-minute challenge, throttle 10 per 5 minutes with an IP budget four times wider. All match Rust except `MinPasswordLength`. `TOTP-REPLAY` and `SESSION-STORE` come from the parity check against `Bindles/ironauth/PARITY.md` on 2026-12-15, not from the chat summary.

## Next move recorded before the wipe

1. Write `SUBDOCTRINE.md`, `BATTERIES.md`, `CONFORMANCE.md` (and this board) into files.
2. Start B-01 i18n contract and AUTH-11 mail/i18n.
3. Add `auth.scopes` vectors to both ports' `conformance/vectors.json`, then implement Rust AUTH-01 (C-01..C-06), then Go GSC cards.
4. Start reload-budget cards H-01/H-02.

**Backup status (2026-12-15):** all four chat documents are written in `Bindles/wipe-backup-2026-12-15/design/tiny-iron/`. Public `Bindles/iron` main `579de68` has later full doctrine, batteries, conformance, board and auth-scopes docs. Public `Bindles/ironauth` main `00e0ee1` has the parity contract and Go auth code.

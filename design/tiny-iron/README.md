# Tiny Iron design work — recovered chat docs

These files preserve the Tiny Iron design work from the Freebuff chats before the PC wipe on 2026-12-15. The full chat prose is not stored in this repo. These files capture the decisions, budgets, test IDs and task IDs, and restate in full the documents whose exact original wording was not kept in the session summary.

Status: chat-recovered design docs, pushed to the private backup repo [Bindles/wipe-backup-2026-12-15](https://github.com/Bindles/wipe-backup-2026-12-15) before the wipe. Longer public versions of some of this work exist in [Bindles/iron](https://github.com/Bindles/iron) (main `579de68`) and [Bindles/ironauth](https://github.com/Bindles/ironauth) (main `00e0ee1`):

- [Bindles/iron/SUBDOCTRINE.md](https://github.com/Bindles/iron/blob/main/SUBDOCTRINE.md) — fuller product doctrine (v1.0, 2026-12-14).
- [Bindles/iron/KANBAN.md](https://github.com/Bindles/iron/blob/main/KANBAN.md) — fuller board for the public Tiny Iron program.
- [Bindles/iron/AUTH_SCOPES.md](https://github.com/Bindles/iron/blob/main/AUTH_SCOPES.md) — fuller auth-scopes and mounts design. It sketches a simpler top-level scope map; the versioned `auth.v2` envelope in `auth-v2-session-envelope.md` is the chat spec of record and must be reconciled before code.
- [Bindles/ironauth/PARITY.md](https://github.com/Bindles/ironauth/blob/main/PARITY.md) — canonical Rust/Go auth contract; it still records an open Go TOTP replay gap.
- [Bindles/iron/go/PORTING.md](https://github.com/Bindles/iron/blob/main/go/PORTING.md) — creation record for the older in-iron Go auth copy.

## Files

- `SUBDOCTRINE.md` — Tiny Iron doctrine: 11 principles, 4 non-goals, fixed decisions, reload budget and the Go rule.
- `BATTERIES.md` — batteries plan for 1.0 and the known gaps.
- `CONFORMANCE.md` — conformance plan, auth test IDs, defaults and Go parity gaps.
- `auth-v2-session-envelope.md` — AUTH-01 `auth.v2` session envelope spec, U1–U17 and T1–T10 test IDs, and C-01..C-06 cards.
- `GO-PARITY.md` — Go parity plan: GSC-00..GSC-30 for Go auth parity. The related Go host and `Bindles/gohotreload` worker rule stay in `KANBAN.md` and `SUBDOCTRINE.md`.
- `KANBAN.md` — the task board: existing card ranges, new AUTH/Go/i18n/reload cards, known gaps and delivery order.

## What was recovered, and what was restated

Recovered from the session summary: the doctrine name, the reload budget, the ORM and auth scope, the 1.0 database choice, the missing batteries, the worker plan, the `auth.v2` shape and test IDs, the board card ranges, the locked decisions and the known gaps.

Not captured word for word: the exact original wording of all 11 principles and 4 non-goals, the titles of the older board cards, and the individual GSC card titles. Those sections are restated from the recorded decisions and say so in the file. Check the public docs above before treating any restated wording as final.

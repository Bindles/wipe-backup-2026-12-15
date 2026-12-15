# Tiny Iron kanban board — recovered state

Method: break the work into kanban cards and run them in parallel with the `Bindles/skills` `parallel-delivery` skill. The repo URL `github.com/bindles/skill` is a 404; the real repo is `Bindles/skills`.

## Existing cards (titles not kept in the summary)

- I-00..03, I-10..13, I-20..22
- V-01..05
- P-01..06
- AX-00..05
- LV-00+
- RC-01/02
- GO-00..03

## New cards planned

- **SUBDOCTRINE / BATTERIES / CONFORMANCE** docs at the iron repo root.
- **AUTH-01** Rust `auth.v2` session envelope: C-01 to C-06.
- **Go parity:** GSC-00 to GSC-30.
- **B-01:** i18n contract.
- **AUTH-11:** mail and i18n.
- **Reload budget:** measure each phase against 40 / 200 / 10 / 20 ms = 270 ms.
- **Conformance:** add `auth.scopes` vectors to both `conformance/vectors.json` copies first; fail first in both ports.

## Next move before the wipe

1. Write `SUBDOCTRINE.md`, `BATTERIES.md`, `CONFORMANCE.md`.
2. Start B-01 i18n contract and AUTH-11 mail/i18n.
3. Add `auth.scopes` vectors to both ports' `conformance/vectors.json`, then implement Rust AUTH-01, then Go GSC cards.
4. Start reload-budget cards.

## Known gaps

- **G1:** ORM has no destroy, no `--pretend`, no marker.
- **G2:** ORM has no `belongs_to` derive/select.
- **A11:** ORM has no derived `has_many_through`.
- `iron-jobs` has no scheduler.
- `iron-storage` has no S3.
- No seeds command.
- Go auth: `SignOut` wipes the session; `MinPasswordLength` is 12 (Rust is 15).

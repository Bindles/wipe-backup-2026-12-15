# Conformance plan

Planned root doc for the iron repo. Recovered from the 2026-12-15 chats; a longer public `Bindles/iron/CONFORMANCE.md` exists (v1.0, 2026-12-14).

## Auth conformance

- Extend the existing `conformance/vectors.json` auth kit now. Do not wait for a wider kit.
- Add `auth.scopes` vectors to **both** copies of `conformance/vectors.json`.
- Write the vectors first and make them fail in both ports (Rust and Go).
- Auth cases are HTTP-only. The storage shape may differ between the Rust and Go ports.
- Go `SignOut` currently destroys the whole session. That is a scope-wipe risk under `auth.v2` and must be fixed before scope vectors can pass.
- A feature is supported only when both ports pass the same case files; a case that only one port runs is a parity gap, not a feature.

## AUTH-01 test IDs

- **Unit:** U1–U17.
- **Integration:** T1–T10.
- **T1, T3 and T7** prove that two scopes survive sign-in and sign-out of the other scope.
- Full case definitions are in [`auth-v2-session-envelope.md`](auth-v2-session-envelope.md).
- Go parity card plan: [`GO-PARITY.md`](GO-PARITY.md) (GSC-00..GSC-30).

## Defaults checked on 2026-12-15

Checked against Rust `crates/iron-auth-core/src/config.rs` and Go `Bindles/ironauth` main `00e0ee1`, `auth/types.go`.

| Setting | Rust | Go (checked) | Target |
|---|---|---|---|
| Session timeout | 30 min | 30 min | aligned |
| Remember me | 30 days | 30 days | aligned |
| Max attempts | 5 | 5 | aligned |
| Password length | 15–128 | `MinPasswordLength` 12, max 128 | raise Go minimum to 15; release note |
| Login throttle | 10 per 5 min; IP budget 4× wider | 10 per 5 min; IP budget 4× wider | aligned; scope account keys under AUTH-01 |
| TOTP | 30 s period, skew 1, 6 digits, 10 recovery codes, 5 min challenge | same | aligned |

The earlier recovered note said "check" for Go timeout, remember and max attempts. The check above confirms those three already align; only `MinPasswordLength` is off by default.

## Cards

- **AUTH-01** session envelope: **C-01 to C-06** (Rust). Later public `KANBAN.md` reuses C-01..C-07 for docs; see the ID note in `KANBAN.md`.
- **Go parity:** **GSC-00 to GSC-30**; see `GO-PARITY.md`. The public board's gate card is `GO-AUTH-01`.
- **AUTH-11:** mail and i18n.
- **B-01:** i18n contract.
- **Reload budget:** measure against 40 / 200 / 10 / 20 ms = 270 ms (H-01/H-02).

## Existing board ranges

I-00..03, I-10..13, I-20..22, V-01..05, P-01..06, AX-00..05, LV-00+, RC-01/02, GO-00..03. Titles not preserved in the summary are covered in `KANBAN.md`; the full public board is `Bindles/iron/KANBAN.md`.

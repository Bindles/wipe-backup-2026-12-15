# Conformance plan

Planned root doc for the iron repo. Recovered from the session summary.

## Auth conformance

- Extend the existing `conformance/vectors.json` auth kit now. Do not wait for a wider kit.
- Add `auth.scopes` vectors to **both** copies of `conformance/vectors.json`.
- Write the vectors first and make them fail in both ports (Rust and Go).
- Auth cases are HTTP-only. The storage shape may differ between the Rust and Go ports.
- Go `SignOut` currently destroys the whole session. That is a scope-wipe risk under `auth.v2`.

## AUTH-01 test IDs

- **Unit: U1–U17.**
- **Integration: T1–T10.**
- **T1, T3 and T7** prove that two scopes survive sign-in and sign-out of the other scope.

## Defaults to align (Rust vs Go)

| Setting | Rust | Go |
|---|---|---|
| Session timeout | 30 min | check |
| Remember me | 30 days | check |
| Max attempts | 5 | check |
| Password length | 15–128 | `MinPasswordLength` is 12 |

## Cards

- **AUTH-01** session envelope: **C-01 to C-06**.
- **Go parity:** **GSC-00 to GSC-30**.
- **AUTH-11:** mail and i18n.
- **B-01:** i18n contract.
- **Reload budget:** measure against 40 / 200 / 10 / 20 ms = 270 ms.

## Existing board ranges

I-00..03, I-10..13, I-20..22, V-01..05, P-01..06, AX-00..05, LV-00+, RC-01/02, GO-00..03. The summary did not keep the titles of those cards.

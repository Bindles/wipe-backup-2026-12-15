# Batteries plan for 1.0

Planned root doc for the iron repo. Recovered from the 2026-12-15 chats; a longer public `Bindles/iron/BATTERIES.md` exists (2026-12-14, 504 lines).

## At 1.0

| Area | Status |
|---|---|
| Databases | SQLite and Postgres |
| ORM | Rails Active Record shape. First slice: associations, validations, callbacks |
| Auth | Devise parity: 8 modules complete; `registerable` lacks account deletion; `omniauthable` is Google-only; API tokens live in `iron::auth` |
| Hot reload | Best in class; 270 ms budget (40 detect + 200 build + 10 swap/warm + 20 paint) |
| Conformance | Shared vectors in `conformance/vectors.json`; extend the auth kit first; `auth.scopes` in both copies |
| Proof apps | `examples/reference`, blog, SaaS, API |

## Missing batteries and known gaps

- **Scheduler:** `iron-jobs` has no scheduler. Add one (B-02).
- **Notifications:** missing. Add as an optional battery (B-03).
- **Seeds:** no `seeds` command. Add one (B-04).
- **i18n:** missing. Start with contract card **B-01**; mail and i18n are **AUTH-11**.
- **iron-storage:** no S3 backend (ST-01).
- **ORM:**
  - **G1:** no `destroy`, no `--pretend`, no marker (I-10).
  - **G2:** no `belongs_to` derive/select wiring (I-20).
  - **A11:** no derived `has_many_through` (I-11).
- **Go hot reload worker:** new repo `Bindles/gohotreload`. One `Worker` interface with process and shared-library backends. Measure first; then choose the default. Process wins a tie because unload is real.
- **Go auth parity:** GSC-00..GSC-30 in [`GO-PARITY.md`](GO-PARITY.md). Go currently lacks scopes and has a scope-wiping `SignOut`; its default minimum password length is 12 vs Rust 15. It also has an open TOTP one-use replay gap recorded in `Bindles/ironauth/PARITY.md`.
- **Go shared session store:** ships an in-memory store only; the shared-backend seam is not shipped (GSC-25).

## Rules

- Every battery stays optional.
- Every battery has a clear removal path.
- Every gap gets a board card.
- A feature that only one host can have is marked partial or is not doctrine.

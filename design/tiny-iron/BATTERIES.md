# Batteries plan for 1.0

Planned root doc for the iron repo. Recovered from the session summary.

## At 1.0

| Area | Status |
|---|---|
| Databases | SQLite and Postgres |
| ORM | Rails Active Record shape. First slice: associations, validations, callbacks |
| Auth | Devise parity: 8 modules complete; `registerable` lacks account deletion; `omniauthable` is Google-only; API tokens live in `iron::auth` |
| Hot reload | Best in class; 270 ms budget (40 detect + 200 build + 10 swap/warm + 20 paint) |
| Conformance | Shared vectors in `conformance/vectors.json`; extend the auth kit first |
| Proof apps | `examples/reference`, blog, SaaS, API |

## Missing batteries and known gaps

- **Scheduler:** `iron-jobs` has no scheduler. Add one.
- **Notifications:** missing. Add as an optional battery.
- **Seeds:** no `seeds` command. Add one.
- **i18n:** missing. Start with contract card **B-01**; mail and i18n are **AUTH-11**.
- **iron-storage:** no S3 backend.
- **ORM:**
  - **G1:** no `destroy`, no `--pretend`, no marker.
  - **G2:** no `belongs_to` derive/select.
  - **A11:** no derived `has_many_through`.
- **Go hot reload worker:** new repo `Bindles/gohotreload`. One `Worker` interface with process and shared-library backends. Measure first; then choose the default.

## Rules

- Every battery stays optional.
- Every battery has a clear removal path.
- Every gap gets a board card.

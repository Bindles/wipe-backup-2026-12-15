# Tiny Iron — subdoctrine

**Doctrine name:** Tiny Iron  
**Planned location:** `SUBDOCTRINE.md` at the iron repo root  
**Shape:** 11 principles, 4 non-goals

## Iron rule

Copy the Rails shape, not hidden behavior. Keep each piece explicit and optional.

## Fixed decisions

- **Hot reload is a core feature and must be best in class.** Reload budget: 40 ms detect + 200 ms build + 10 ms swap/warm + 20 ms paint = **270 ms**.
- **Batteries included, each piece optional.** Every battery has a removal path.
- **ORM:** match Rails Active Record 1:1. First slice: associations, validations, callbacks.
- **Auth:** full Devise parity. Put every gap on the task board instead of hiding it.
  - Complete: 8 Devise modules.
  - Partial: `registerable` lacks account deletion; `omniauthable` is Google-only.
  - API tokens already exist inside `iron::auth`.
- **Databases at 1.0:** SQLite and Postgres.
- **Batteries missing for 1.0:** scheduler, notifications, seeds, i18n.
- **Go worker:** a new repo, `Bindles/gohotreload`. Process and shared-library backends sit behind one `Worker` interface. Pick the default by measurement.
- **Conformance:** extend the existing `conformance/vectors.json` auth kit now; do not wait for a wider kit.
- **Reference app:** `examples/reference`. Proof apps: reference, blog, SaaS, API.
- **Parallel delivery:** board shaped by `Bindles/skills` `parallel-delivery/SKILL.md`.

## Not recovered

The session summary did not keep the exact wording of all 11 principles and 4 non-goals. Recover them from the Freebuff chat history, or restate them before writing `SUBDOCTRINE.md` into the iron repo.

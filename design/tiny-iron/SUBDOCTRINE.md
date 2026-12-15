# Tiny Iron — subdoctrine

**Status:** recovered from the 2026-12-15 Freebuff chats before the PC wipe. The exact original wording of all 11 principles and 4 non-goals was not preserved in the session summary, so those sections are a faithful restatement of the recorded decisions. A longer public product doctrine exists at `Bindles/iron/SUBDOCTRINE.md` (v1.0, 2026-12-14); use it for fuller prose, but keep the decisions here unchanged.

**Planned location:** `SUBDOCTRINE.md` at the iron repo root  
**Shape:** 11 principles, 4 non-goals

## The Iron rule

Copy the Rails shape, not hidden behavior. Keep each piece explicit and optional.

## The one sentence

Iron is built to be the fastest, smallest way to ship a complete web app in Rust, with Go as the second host. It copies the Rails shape without hiding how it works, includes batteries but keeps every piece optional, and makes hot reload plus request tracing the loop a person and an AI use to build the app together.

## The 11 principles

1. **Copy the Rails shape, not hidden behavior.** The target is a Rails-shaped API. If Rails does something by hidden convention, Iron names the file or refuses the feature. A percentage in a slide is not a count.
2. **Keep every piece explicit and optional.** Batteries are included, but each battery has a removal path and an app that removes it still builds. The light rule: a battery is small enough to read in one sitting and remove in one line.
3. **Hot reload is the core feature and must be best in class.** Save a file and the running app shows the change. Code, templates, styles and routes reload. The socket never rebinds, and running requests finish on the code they started with. Hot reload is not a demo extra; it is how a person and an agent see what the other just did.
4. **Meet the 270 ms reload budget.** Save-to-screen is **40 ms detect + 200 ms build + 10 ms swap/warm + 20 ms paint = 270 ms**. Measure every stage on `examples/reference`, with the machine and commit recorded. A reload feature is not done until it meets the bar. A number without a measurement is not a result.
5. **The host owns what survives.** The listener, database pool, sessions and telemetry live in the host. Each reload builds fresh app state. State moves between generations only when the host owns it. Docs name what resets, such as in-memory throttle counters.
6. **A bad change never takes the app down.** The old generation keeps serving. A failed build shows file and line on the error page. Identical bytes are not swapped. A failed build is a page, not a dead process.
7. **Every request shows its path.** One trace, two views: a picture for a person and JSON for an agent. Route, middleware, controller, queries, render and total time are visible. After a reload, replay the last request and compare the time. Hot reload shows the code change; the trace shows what the change did.
8. **Match Rails Active Record 1:1.** The ORM target is Rails Active Record, not a loose resemblance. The first slice is associations, validations and callbacks. The proof is ported Rails ORM test cases; until those pass, "1:1" is a direction, not a claim.
9. **Match Devise, and put every gap on the board.** Full Devise parity is the goal. Eight modules are complete. `registerable` lacks account deletion. `omniauthable` is Google-only. API tokens already live in `iron::auth`. A missing feature is a card, not hidden behavior.
10. **One contract, every host.** A feature is supported only when the shared conformance cases pass on every host that claims it. Auth cases are HTTP-only; Rust and Go may store data differently. Go is the second host and gets the same reload bar and the same cases. A feature only one host can have is not doctrine; mark it partial.
11. **Publish numbers on one reference app.** Clean build, cold start, requests per second, and save-to-screen are measured on `examples/reference` and published with the machine and commit every release. The reference app is fixed so numbers cannot move with a generator. No unmeasured performance claim.

## Fixed decisions from the chats

- **Hot reload:** best in class and a core feature. Reload budget: 40 ms detect + 200 ms build + 10 ms swap/warm + 20 ms paint = **270 ms**.
- **Batteries:** included, each piece optional. Every battery has a removal path.
- **ORM:** match Rails Active Record 1:1. First slice: associations, validations, callbacks.
- **Auth:** full Devise parity. Put every gap on the task board instead of hiding it.
  - Complete: 8 Devise modules.
  - Partial: `registerable` lacks account deletion; `omniauthable` is Google-only.
  - API tokens already exist inside `iron::auth`.
- **Auth-01:** `auth.v2` session envelope. One session key `auth.v2`, one JSON string, scopes keyed by name, per-scope tables. Legacy flat keys map to the `user` scope. Malformed or unsupported envelopes fail closed. See `auth-v2-session-envelope.md`.
- **Databases at 1.0:** SQLite and Postgres.
- **Batteries missing for 1.0:** scheduler, notifications, seeds, i18n.
- **Go worker:** a new repo, `Bindles/gohotreload`. Process and shared-library backends sit behind one `Worker` interface. Pick the default by measurement; process wins a tie because unload is real.
- **Conformance:** extend the existing `conformance/vectors.json` auth kit now; do not wait for a wider kit. Add `auth.scopes` vectors to both copies of `conformance/vectors.json`. Write the vectors first and make them fail in both ports before implementation.
- **Reference app:** `examples/reference`. Proof apps: reference, blog, SaaS, API.
- **Parallel delivery:** board shaped by `Bindles/skills` `parallel-delivery/SKILL.md`. One owner per file, contracts first, narrow checks per card, waves of at most six.

## The reload bar

| Stage | Budget | Last measured at handoff (2026-12-12) |
|---|---|---|
| Detect the save | 40 ms | 250 ms watcher poll |
| Rebuild | 200 ms | 280 ms cargo and build on the demo guest |
| Swap, warm, first request | 10 ms | 3.1 ms stage + load + warm; 0.64 ms first request; swap p50 8.66 ms, p95 9.53 ms |
| Paint the change | 20 ms | SSE push stream; 500 ms fallback poll |
| **Total** | **270 ms** | **about 540 ms end to end** |

The gap was mostly the watcher poll. Lowering the dev poll from 250 ms to 40 ms is a setting, not a rewrite, and was the first measurable win. The budget is the bar, not a current claim; a feature is not done until it meets the bar on the reference app.

## The Go rule

One interface, two backends, the same cases.

| Concern | Rule |
|---|---|
| Interface | `Worker`: load, handle, stream, warm, shutdown |
| Backends | process and shared library |
| Cases | both run the full conformance set |
| Default | whichever wins on `examples/reference`; process wins a tie because unload is real |
| Home | `Bindles/gohotreload` |

The shared-library path keeps the exact C symbols and envelope. The process path keeps the same envelope over a local socket. Only the unload mechanism differs, and that is the part Go cannot do safely in one address space.

**The doctrine rule:** no feature that only one host can have. If Go cannot meet the bar, the feature is marked partial or it is not doctrine.

## Non-goals

1. **No hidden callbacks or implicit magic.** If Rails does it by magic, Iron names the file or refuses the feature.
2. **No required container, cloud account or external service to start.** A local app is the default, not a hosted product.
3. **No feature that only one host can have.** The Go rule. If Go cannot meet the bar, the feature is marked partial or it is not doctrine.
4. **No breaking release without a migration command.** An upgrade is a command with a report, not a paragraph in a changelog.

### Guardrails from the longer product doctrine

These were added in the later public `SUBDOCTRINE.md`; they are recorded here so the restated 4 non-goals above do not lose them:

- No performance claim without a benchmark in the same change.
- No second way to do the same thing without a named seam.
- No limitation that a user discovers only in production.
- No test that cannot fail.

## What this decides

| Decision | Consequence |
|---|---|
| Hot reload is line one, not a tool | Reload work is on the critical path, not a nice-to-have |
| "State kept" means host state | Sessions and pools survive; app-memory counters reset, and the docs say so |
| The reference app is fixed | The four numbers cannot move with the generator |
| The trace is one format, two views | The viewer and the agent read the same JSON; no second instrumentation |
| Go gets the same bar | No lower bar for host two; a feature may be iron-only, but it is marked |
| Rails compatibility is counted | A real app and a route table decide, not a feature matrix |
| Auth cases are HTTP-only | Rust and Go may choose different storage shapes and still pass the same cases |

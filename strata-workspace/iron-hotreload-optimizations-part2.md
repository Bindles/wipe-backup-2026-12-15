# Hot reload deep-research addendum (Part 2) — delusional scope, ranked by bang-for-buck

Stacks on top of `iron-hotreload-optimizations.md` (Part 1, items 1.1-3.4). This
part goes deeper: it attacks the **cargo invocation floor**, the **memory
footprint per generation**, the **true input set of a build**, and
**cross-generation state** — the four places where the reload loop's cost is
structurally baked in rather than incidental. Every item gets a bang-for-buck
score (★1-5 payoff, S/M/L effort) so the author can take the cheap wins first
and treat the delusional ones as options, not obligations.

Sources consulted: [Rust linkage reference](https://doc.rust-lang.org/reference/linkage.html),
[sccache for Rust](https://earthly.dev/blog/rust-sccache/),
[sccache compile-time case study](https://medium.com/@SecSamDev/speed-up-rust-compile-times-with-sccache-1bfbc1773f0e),
[mold](https://github.com/rui314/mold) and its
[Windows port](https://github.com/kkent030315/mold),
[notify crate docs (inotify inode caveat)](https://docs.rs/notify/latest/notify/),
[bevy_dylib precedent for dynamic crate linking](https://stackoverflow.com/questions/75903098/dynamic-linking-between-crates).

---

## A. Killing the cargo invocation floor

Even a no-op `cargo build` pays a fixed tax: manifest parse, workspace resolve,
freshness checks, target-dir lock. That's ~100-300 ms per invocation and it is
paid on *every* detected change, including ones that don't touch the worker.

### A1. Pre-build content-hash skip — never invoke cargo for unchanged inputs ★★★★★ / S
**Where:** `hotreload-cli/src/main.rs` development loop; `builder.rs`.
Part 1's item 1.5 skips the *load* when the artifact bytes didn't change. This
goes one step earlier: before spawning cargo, hash the guest's input set
(with Part 1's 1.1 stat cache + 1.3 fast hash, this is ~ms). If the input
fingerprint equals the fingerprint of the last *successful* build, skip cargo
entirely and print "inputs unchanged". This kills the whole invocation floor
for formatter no-ops, comment edits, and watcher false positives (e.g. an
editor touching a file that isn't in the build's true input set — see C1).
**Risk:** none; it's a strict superset of 1.5's skip. Store the last-good
fingerprint in `State` next to the artifact hash.

### A2. sccache for the cold path ★★☆☆☆ / S (but huge on first build)
**Where:** `builder.rs` build invocation.
sccache caches rustc outputs keyed by content, so the *first* build (and any
build after `cargo clean`, toolchain switch, or target-dir deletion) reuses
every dependency compilation instead of recompiling the tree. Published case
studies show 45 min → 5 min class improvements on large trees
([Earthly](https://earthly.dev/blog/rust-sccache/),
[Medium](https://medium.com/@SecSamDev/speed-up-rust-compile-times-with-sccache-1bfbc1773f0e)).
For the steady-state dev loop it adds little (cargo's own incremental cache
already covers it), so: **detect sccache, use it only for the first build**,
and document `RUSTC_WRAPPER=sccache` as a recommended setup rather than
forcing it. **Effort S** (docs + optional builder flag), payoff concentrated
in the one build users actually wait through.

### A3. Inline profile overrides via `cargo --config` — no manifest edits ★★★☆☆ / S
**Where:** `builder.rs:104-119`.
Part 1's 1.6 wanted a `Fast` profile; the clean mechanism is cargo's
`--config` flag, which applies profile/flag overrides for this invocation only:
`cargo build --config "profile.dev.debug=1" --config "build.rustflags=[...]"`.
This keeps the author's promise of "never touch the user's workspace config"
while getting the debuginfo/linker wins. Combine with A4's linker flags.

### A4. Linker flags, now with the Windows precedent ★★★★★ / S
**Where:** same as A3.
Part 1 flagged mold/lld; the research confirms mold now has a maintained
[Windows port](https://github.com/kkent030315/mold), so a single
"fast linker when available" builder option covers all three platforms.
Detection: try the flag, fall back silently if the linker isn't present. Link
time is 3-10x better with mold-class linkers on large cdylibs, and the smaller
artifact compounds with Part 1's 1.4 (stage) and D1 (RSS).

---

## B. The delusional one: split heavy dependencies into shared libraries ★★★★★ / L

**The idea (bevy_dylib pattern).** A Rust cdylib statically links its entire
dependency tree, so every reload links — and loads — hundreds of MB of
dependency code that *never changes between reloads*. The
[bevy_dylib](https://stackoverflow.com/questions/75903098/dynamic-linking-between-crates)
trick proves the alternative: build the stable heavy deps once as
`cdylib`+`rlib` shared libraries, and let the worker cdylib be a *thin*
library that dynamically links them at load time.

**What it buys, compounded:**
- **Link time:** the worker links only its own crate → 5-20x faster rebuilds
  (this is the single biggest structural win available).
- **Artifact size:** thin worker `.so`/`.dll` of a few MB instead of 100-500 MB
  → Part 1's 1.4 stage becomes trivial even without hardlinks; A1/A2 caches
  stay hot.
- **Memory:** dependencies are mapped **once per host process**, shared by
  every generation → per-reload RSS growth drops ~10x; old generations stop
  dragging a full copy of the dependency tree with them (D3).
- **Load time:** mapping a few-MB library instead of hundreds → tens of ms.

**Cost and risks (why it's L):** platform-specific dynamic-linking mechanics
(rpath on Linux, DLL search path on Windows — the worker must find the dep
libraries; version/ABI fingerprinting per dep library so a stale dep can't be
mixed with a new worker; the host loader must load dep libraries *before* the
worker and keep them alive for the worker's lifetime). The Rust linkage
[reference](https://doc.rust-lang.org/reference/linkage.html) documents the
static-library caveats this design sidesteps by going fully dynamic. This is
exactly the kind of thing that should be an **opt-in `hotreload` experiment**
for large workers, gated behind a builder flag (`--split-deps`), with the
monolithic path remaining the default.

**Bang-for-buck verdict:** the only change that makes *all four* cost centers
smaller at once; worth prototyping once the Part 1 cheap wins are in.

---

## C. Watching the true input set

The watcher today guesses: "manifest + `src/`". The build's *actual* inputs are
whatever rustc/cargo consumed. Guessing wrong means false reloads (A1 can't
catch what isn't watched) and missed reloads.

### C1. Dep-info-driven watch set ★★★★★ / M
**Where:** `builder.rs` (cargo already speaks JSON) + `watch.rs`.
Cargo/rustc emit **dep-info** (`.d` files) listing every file a compilation
actually read, and `--message-format=json` artifact messages can be extended
to carry them. Parse that and watch *exactly* the files cargo consumed, plus
the manifest. For a monorepo worker this shrinks the watch set from "whole
tree" to "the dozen files this build reads" — detection scans become
microseconds even before A1's stat cache, and false positives from unrelated
edits (docs, tests, other packages) disappear entirely.
**Effort M** (parse dep-info, rebuild watch list after each build); payoff is
structural. Combined with A1, a save that doesn't touch a real input costs
literally nothing.

### C2. Git-tracked baseline ★★★★☆ / S
**Where:** `watch.rs` / CLI defaults.
When the worker is a git checkout, seed the watch set from `git ls-files`
(tracked files only) instead of a recursive walk. One subprocess at startup;
instantly correct for repos with build artifacts, vendored dirs, or node_modules
lying around. Keep the recursive fallback for non-git trees. Cheap and
complements C1.

### C3. inotify inode caveat — watch parent dirs, not files ★★★☆☆ / S (correctness)
**Where:** Part 1's 1.2 event-watching implementation.
The [notify docs](https://docs.rs/notify/latest/notify/) call out the trap:
inotify watches follow an *inode*, so when an editor replaces a file (unlink +
create), the watch dies silently and subsequent saves are never seen. The
documented fix: **watch parent directories non-recursively** and filter events
by path. Any event-based watcher in hotreload must do this or it will
"work" in tests and fail in real editors. Cheap to get right at design time,
painful to discover later.

---

## D. Memory deep cuts

### D1. debuginfo ↔ RSS synergy ★★★☆☆ / S
Part 1's 1.6 cuts debug info for link time; on Linux the debug info also lives
*inside* the mapped `.so`, so `debuginfo=0/1` directly cuts mapped RSS per
generation. One flag, two wins. (Windows keeps debug info in `.pdb`, so the RSS
win is platform-conditional — say so in the docs.)

### D2. Protocol buffer pooling ★★☆☆☆ / S
**Where:** `protocol.rs` encode/decode, `host.rs`, `guest.rs`.
Every request allocates fresh encode buffers (and base64 text buffers, until
Part 1's 2.2 lands). Keep a small per-generation pool of reusable `Vec<u8>`
buffers (a thread-local or `Mutex<Vec<Vec<u8>>>` free-list) sized to typical
envelopes. Modest win under load, trivial effort, no semantic change.

### D3. Shared dependency mapping bounds RSS ★★★★☆ / (via B)
With B in place, N generations map the dependency libraries **once**; only the
thin workers multiply. Without B, RSS grows roughly linearly with retained
generations. This is the memory argument for B, and the measurement plan (G)
should track "RSS per retained generation" as the headline number.

### D4. Prefetch staged pages before load ★★☆☆☆ / S (Linux only)
**Where:** `loader.rs` stage/load.
After staging (or hardlinking), `madvise(MADV_WILLNEED)` / read-ahead the
artifact so `Library::new`'s lazy page faults don't serialize disk reads during
symbol resolution. Tiny, platform-conditional nicety; skip on Windows.

### D5. Bounded temp-dir GC ★★★☆☆ / S
Carry-over from Part 1's 3.3, upgraded: with hardlink staging (1.4) staged
files are directory entries only, but a long-lived dev session that reloads
hourly still accumulates entries. Sweep `hotreload-generations` at startup for
entries older than N hours (and don't sweep ones an `Arc<Generation>` still
references — track live staged paths in a sidecar file or just use age, since
live generations are minutes old at most).

---

## E. Cross-generation state — the delusional frontier (options, not recommendations)

The design docs are honest that state is per-generation. These are the "insane
scope" answers to the three things that actually hurt when that's true. Mark
each **expensive**; none should land before A-C.

### E1. Connection-broker sidecar for databases ★★☆☆☆ / L
New generation = fresh state = fresh DB connections = a reconnect storm on
every save, plus lost prepared statements. Answer: a tiny host-owned (or
sidecar) **Postgres/MySQL wire-protocol proxy** on localhost; the worker just
connects to `127.0.0.1:<port>` like any client. The broker holds the real pool
and survives generations, so reloads cost one cheap local connect instead of a
TLS+auth round trip, and the "don't put a pool in the reloadable library" rule
becomes "point at the broker". Precedent: every language ecosystem does this
with pgbouncer; doing it in-process in the hotreload host is the delusional
version. **Verdict: real pain, real fix, but L effort — document as the
escape hatch, don't build first.**

### E2. Host-side content-hash view/template cache ★★★☆☆ / M
iron's view engine compiles ERB-shaped templates; every generation recompiles
them. A host-owned cache directory keyed by *template content hash* (host
computes hashes, workers read precompiled artifacts for hashes they recognize)
moves view compilation off the per-generation critical path for unchanged
templates. Keeps the byte-boundary pure (files, not Rust values), and pairs
beautifully with A1 (only changed templates recompile). **Verdict: the best
cost/benefit of the delusional tier** for view-heavy apps.

### E3. External session store reminder ★☆☆☆☆ / S (docs only)
Sessions surviving reloads is already solved by iron's store seams
(`iron/src/session.rs`, auth store crates) — the hotreload docs just need to
say "put sessions in the host-side store, not the worker" so developers stop
losing them on every save. Zero code, real developer-hours saved.

---

## F. Request-path extras (small, after Part 1's Tier 2)

### F1. Sync fast path — skip `spawn_blocking` when the worker is sync-only ★★☆☆☆ / S
`export_handler!` workers are synchronous closures; the host still pays
`spawn_blocking` thread hand-off per request. Add a protocol flag bit (v2,
from Part 1's 2.2) where the worker declares "sync-only, no runtime"; the host
then dispatches inline on the async thread *only* when the handler is
documented non-blocking — or, safer, keep spawn_blocking but with a pre-sized
pool. Small win; the bigger concurrency fix remains Part 1's 2.1 (guest
multi-thread runtime).

### F2. Warm connections at swap time ★★☆☆☆ / S
After `reload_from`, fire the Part 1 2.4 warm request *and* open the worker's
outbound resources it declares (via a new optional `hot_reload_warm` export
the worker may define) so the first real request doesn't pay lazy-init costs.
Extends 2.4; optional export keeps it non-breaking.

---

## G. Proof harness (turns "delusional" into "measured")

Extend Part 1's measurement plan with these headline metrics, captured
before/after each item with `hyperfine`-style repeat runs:

| Metric | What it proves |
|---|---|
| Detection p50/p99 (write → `wait()` returns), 1k & 10k-file trees | C1/C2, Part 1's 1.1/1.2 |
| Cargo invocations per save burst | A1, C1 (target: 0 for no-op saves) |
| Rebuild wall time, split detect/build/link/load | A3/A4, B |
| Stage time for a 200 MB artifact | Part 1's 1.4 |
| **RSS per retained generation** | D1/D3 (the memory headline) |
| Peak RSS across 20 reloads | B, D5 |
| First-request-after-swap latency | Part 1's 2.4, F2 |
| Throughput at 50 concurrent requests | Part 1's 2.1 |

Acceptance thresholds that would justify the "order of magnitude" claim:
detection < 20 ms p99 on a 10k-file tree; no-op saves costing zero cargo
invocations; rebuild wall time < 1 s for a mid-size worker; RSS per generation
< 50 MB.

---

## Consolidated bang-for-buck scorecard (Part 2 items)

| # | Item | Payoff | Effort | Verdict |
|---|------|--------|--------|---------|
| A1 | Pre-build input-hash skip | ★★★★★ | S | **Do now** — kills the cargo floor |
| C2 | Git-tracked watch baseline | ★★★★☆ | S | **Do now** — one subprocess, big scan win |
| C3 | Parent-dir event watching (inotify fix) | ★★★☆☆ | S | **Do now** — correctness for 1.2 |
| A4 | mold/lld-link detection + fallback | ★★★★★ | S | **Do now** — 3-10x link |
| A3 | `--config` inline profile overrides | ★★★☆☆ | S | **Do now** — clean mechanism for 1.6 |
| D1 | debuginfo ↔ RSS synergy | ★★★☆☆ | S | **Do now** — free with A3/A4 |
| C1 | Dep-info-driven watch set | ★★★★★ | M | **Do soon** — structural, monorepo killer |
| D2 | Protocol buffer pooling | ★★☆☆☆ | S | Do soon, trivial |
| D5 | Bounded temp GC | ★★★☆☆ | S | Do soon |
| A2 | sccache for first build | ★★☆☆☆ | S | Docs + optional flag |
| D4 | madvise prefetch (Linux) | ★★☆☆☆ | S | Optional nicety |
| F1/F2 | Sync fast path / warm exports | ★★☆☆☆ | S | After Part 1 Tier 2 |
| E2 | Host-side view cache | ★★★☆☆ | M | Best of the delusional tier |
| E3 | Session-store docs note | ★☆☆☆☆ | S | Free |
| E1 | Connection-broker sidecar | ★★☆☆☆ | L | Escape hatch, document only |
| B | Split deps into shared libraries | ★★★★★ | L | **Prototype after cheap wins** — the only change that shrinks all four cost centers |

Landing order: A1 → C2 → C3 → A4/A3/D1 (all S-effort wins first) → C1 → D2/D5 →
E2 → then prototype B and (only if pain is real) E1.

---

*Part 2 of the analysis. Builds on `iron-hotreload-optimizations.md`; no files
in the iron tree were modified. Sources linked inline.*
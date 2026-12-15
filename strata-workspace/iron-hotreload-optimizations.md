# Hot reload performance analysis & optimization proposals — Bindles/iron

Scope: `crates/hotreload` (protocol, guest, loader, reloader, builder, watch),
`crates/hotreload-axum` (host + guest bridges), `crates/hotreload-cli` (dev loop).
Reviewed at the current tree (shallow clone, Dec 2026). No code was changed —
these are proposals for the iron core author, each with the file/line it targets,
the mechanism, expected effect, risk, and how to prove it.

The reload loop has four cost centers, in the order they actually hurt:

1. **Change detection** — polling watcher that re-reads and re-hashes every
   watched file, every 250 ms (`watch.rs`, `hotreload-cli/src/main.rs:87`).
2. **Rebuild** — one `cargo build` invocation per change (`builder.rs`).
3. **Stage + load** — full copy of the cdylib to a temp file, then
   `Library::new` + 4 symbol lookups (`loader.rs:302-329`).
4. **Per-request overhead through the seam** — JSON + base64 envelope, ~8 body
   copies, and a single-threaded guest runtime that serializes all requests
   (`protocol.rs`, `hotreload-axum/src/host.rs:154`, `hotreload-axum/src/guest.rs:44`).

Items 1 and 3 are where the "order of magnitude" lives for the *edit→refresh*
loop. Item 4 is where it lives for *request latency/throughput* while served
through the seam.

---

## Tier 1 — Reload loop (edit → new generation)

### 1.1 Stat-gated hashing instead of full re-read every scan
**Where:** `crates/hotreload/src/watch.rs` — `Fingerprint::mix` (lines 38-50)
and `Watcher::scan` (lines 90-100).

**Problem:** Every poll cycle walks the whole tree and `std::fs::read`s every
file in full, then hashes it byte-by-byte. On a mid-size source tree (say 20-50 MB
including vendored or generated files) a scan costs hundreds of milliseconds —
*longer than the 250 ms poll interval*, so detection lags by whole scan cycles
and the watcher burns a core while idle. This is the single biggest latency term
for "edit → detected".

**Change:** Keep a per-file cache `BTreeMap<PathBuf, Entry>` where
`Entry = { len, mtime, hash }`. On scan: `symlink_metadata` every path (one stat
syscall each, microseconds), and only `read` + hash files whose `(len, mtime)`
differs from the cache. Additions/removals come from comparing the fresh path
set against the cache. The Fingerprint is then derived from the cached hashes
so the equality semantics ("same-size rewrite changes the fingerprint",
existing test at `watch.rs:179`) are preserved: a same-size rewrite with a
coarse clock still differs in content hash *when* mtime granularity hides it,
so keep a belt-and-suspenders rule — if `mtime` is unchanged but the file is
within the last N seconds, re-hash anyway; otherwise trust `(len, mtime)`.

**Expected effect:** Steady-state scan cost drops from O(tree bytes) to
O(number of files) syscalls — typically **50-200x cheaper**, which is what makes
a 25-50 ms poll interval (or event-driven watching, 1.2) affordable.

**Risk:** mtime granularity + same-size rewrite is the exact case the current
design defends against; the "recent mtime → always re-hash" rule keeps the
existing guarantee. Document the residual window.

**Prove it:** Bench `Watcher::scan` over a 10k-file tree before/after; assert
scan time < 5 ms steady-state and unchanged detection semantics (the three
existing watch tests must pass unchanged).

### 1.2 OS-event watching with debouncing (keep polling as fallback)
**Where:** `crates/hotreload/src/watch.rs` — `Watcher::wait` (lines 106-116);
`hotreload-cli/src/main.rs:87` (250 ms interval).

**Problem:** Pure polling is a deliberate choice (documented in `HOT_RELOAD.md`
"Polling watcher"), but it caps detection at ~125 ms average and costs a full
scan per tick forever. Editors write in bursts (temp file → rename → format-on-save),
so the loop can also trigger **multiple cargo builds per save**.

**Change:** Add an optional `events` feature using the `notify` crate
(inotify / ReadDirectoryChangesF / FSEvents). On the first event for a watched
root, start a **debounce window** (~75-100 ms): collect events, then take one
stat-gated scan (1.1) and rebuild once. Keep the existing `Watcher` as the
dependency-free fallback and in tests. The `wait()` signature can stay; the
implementation just blocks on an event channel instead of `sleep`.

**Expected effect:** Detection latency from "up to 250 ms + scan time" to
**~5-20 ms**, and idle CPU from "a full scan every 250 ms forever" to ~zero.
Combined with 1.1 this is the order-of-magnitude win on the detection side.

**Risk:** Platform event semantics differ (FSEvents coalesces, inotify has
watch limits on deep trees). Mitigation: events are a *hint*; the stat-gated
scan is still the source of truth, so a missed event degrades to "detected on
next poll tick", never "never detected" — keep a slow safety poll (e.g. 2 s)
alongside events.

**Prove it:** Integration test: write a file, assert `wait` returns within
100 ms; fuzz test: 50 rapid writes produce exactly one rebuild.

### 1.3 Hardware-accelerated content hashing
**Where:** `crates/hotreload/src/watch.rs:53-58` — `feed()` is a scalar
byte-loop FNV-1a (~50-150 MB/s, no auto-vectorization).

**Change:** Replace with `xxh3` (via `twox-hash`) or `blake3` — both are
SIMD/ASIMD-accelerated and available as tiny deps. Keep the FNV value as a
documented fallback for the no-deps build if the author wants to preserve the
current dependency-free property (feature-gate it like 1.2).

**Expected effect:** **10-50x faster per byte** on the files that *are* hashed
(the initial scan and any genuinely-changed file). Matters most for the first
fingerprint and for large single files.

**Risk:** None semantically — the hash is internal; only equality is used.
Fingerprint values change between versions, which is fine (nothing persists them).

### 1.4 Hardlink staging instead of copying the whole cdylib
**Where:** `crates/hotreload/src/loader.rs` — `stage()` (lines 302-329),
`fs::copy` at line 327.

**Problem:** Every reload copies the entire worker DLL to
`%TEMP%/hotreload-generations/...`. Debug cdylibs that statically link the whole
dependency tree are routinely **100-500 MB on Linux** (debug info inside the
`.so`) and tens of MB on Windows. That copy is pure I/O paid on every reload,
plus it doubles peak disk/RAM pressure and litters temp files.

**Change:** Try `std::fs::hard_link(source, staged)` first; fall back to
`fs::copy` when the hardlink fails (cross-device, filesystems without
hardlinks, or the source being a pipe/socket). Hardlinking is safe here and
clever: cargo *unlinks and rewrites* its artifact on rebuild, so the staged
hardlink keeps pointing at the old inode — exactly the "old generation keeps
serving" property the design wants, with zero copy cost. The existing comment
at `loader.rs:160-162` ("on Windows a loaded DLL cannot be replaced") is
satisfied because the staged path is a distinct directory entry.

**Expected effect:** Stage cost from **O(DLL size) copy (~0.1-2 s for a big
debug build) to ~0 ms**. Also removes a large slice of temp-dir churn.

**Risk:** None material; fallback preserves current behavior. One nuance: if
cargo writes the artifact *in place* rather than unlink-rewrite (some versions
do truncate-write), a hardlink would show mutated bytes. Cargo's linker writes
a fresh file, but to be safe the host can verify the staged file's content hash
before loading (cheap when 1.3 is in place) and fall back to copy on mismatch.

**Prove it:** Bench stage+load for a 200 MB artifact; assert stage < 1 ms with
hardlink. Add a test that reloads twice and confirms both generations load.

### 1.5 Skip load-and-swap when the artifact bytes didn't change
**Where:** `crates/hotreload/src/reloader.rs` — `reload_from` (lines 97-111);
`hotreload-cli/src/main.rs:89-101`.

**Problem:** Any fingerprint change triggers a full build → stage → load →
swap, even when the rebuild produced byte-identical output (comment-only edit,
formatter no-op, external build rewriting the same bytes — the `--library` mode
explicitly supports external builders that rewrite artifacts).

**Change:** Hash the artifact after build (xxh3 over the file, ~GB/s with 1.3),
compare against the hash of the currently loaded generation (store it in
`State`), and skip `reload_from` when equal. Print "artifact unchanged; no swap".

**Expected effect:** Eliminates the entire load path for no-op changes; on an
editor with format-on-save this is common. Turns "every save costs a generation
swap + fresh state" into "only real changes do".

**Risk:** None — it's a strict optimization of an idempotent operation. Note
the semantic: state does *not* reset on a no-op swap today either (a swap to a
byte-identical library still constructs fresh state), so skipping it is
strictly *more* consistent.

### 1.6 A `Fast` dev profile: less debug info, faster linker
**Where:** `crates/hotreload/src/builder.rs` — `Profile` (lines 14-22) and
`build()` (lines 97-149).

**Problem:** The dev profile as cargo defaults it carries full debug info; for a
cdylib that means a huge link step and a huge artifact (worst on Linux, where
debug info lives inside the `.so` — which then also makes 1.4's copy expensive).
Link time is often the dominant term of an incremental rebuild.

**Change:** Add `Profile::Fast` that passes, for the worker build only:
- `-Cdebuginfo=1` (line tables only) or `0` for maximum speed,
- on Linux: `-Clink-arg=-fuse-ld=mold` (or `lld`) when available — 3-10x link
  speedups are routine;
- on Windows: prefer `rust-lld` / `lld-link` over the MSVC linker for large
  cdylibs;
- `CARGO_INCREMENTAL=1` explicitly (dev default is already incremental, but
  the host should not let a user's env override it off).
Expose it as a builder method and a CLI flag (`--fast`), and recommend it in
the guest template's `[profile.dev]` instead of mutating global flags.

**Expected effect:** Rebuild wall time **2-10x faster** on medium/large workers,
and smaller artifacts everywhere (which also speeds 1.4 and library load).

**Risk:** Stack traces in panics get thinner (`debuginfo=1` keeps line tables,
so backtraces still work). Make it opt-in per platform with a documented
fallback. Do not touch the user's workspace profile — pass flags through
`RUSTFLAGS`-scoped env for this invocation only, or better, emit a
`.cargo/config.toml` snippet in the docs.

### 1.7 Debounce/coalesce the dev loop itself
**Where:** `hotreload-cli/src/main.rs` — `development_loop` (lines 81-107).

**Problem:** Each fingerprint change immediately spawns a cargo build. With
1.2's event stream (or even with polling), a save-burst can queue several
builds back-to-back; cargo itself is incremental, but each invocation still
pays manifest parsing + freshness checks (~100-300 ms floor) and the loop has
no notion of "the user finished editing".

**Change:** After a change is detected, drain: sleep ~75 ms, re-scan, and only
build if the fingerprint differs from the one at detection time. Repeat until
stable. Also keep a "build in flight" flag so a change during a build simply
sets a dirty bit and triggers exactly one follow-up build (the current code
almost does this via the loop, but an explicit dirty flag makes it obvious and
testable).

**Expected effect:** Fewer cargo invocations per save burst; on format-on-save
workflows this alone can **halve** reloads.

### 1.8 Bind the listener before the first build finishes
**Where:** `hotreload-cli/src/main.rs:42-77` — the first `builder.build()` is
blocking and happens *before* `TcpListener::bind`.

**Problem:** Perceived speed: the server isn't reachable while the initial
(full, non-incremental) build runs, which can be many seconds. The browser/
curl just gets connection-refused.

**Change:** Bind first, serve a placeholder generation ("building…" 503 or a
trivial in-process handler) from the host side, and swap in the real generation
when the first build completes. The `Reloader`/`GenerationSource` seam already
supports any source, so the placeholder can be a tiny host-side implementation
of `GenerationSource` (the trait at `reloader.rs:22-25` exists precisely for
this).

**Expected effect:** No change to total time, but time-to-first-byte for the
dev server drops to ~0 and the "is it up yet?" confusion disappears.

---

## Tier 2 — Per-request cost through the seam

These matter when the author (or a benchmark) measures request latency/throughput
of an app served *through* hotreload, not just the reload loop. The design docs
call this a development tool, so treat these as "make dev-mode behave like
prod-mode" rather than production requirements.

### 2.1 The guest runtime is single-threaded — every request serializes
**Where:** `crates/hotreload-axum/src/guest.rs:40-51` —
`tokio::runtime::Builder::new_current_thread()`.

**Problem:** The host is a multi-threaded axum server and dispatches each request
on `spawn_blocking` (`host.rs:154`), but every blocking thread funnels into the
*same* current-thread runtime inside the guest via `block_on`. Concurrency
through the seam is effectively **1 request at a time**, no matter how many
threads the host has. Any parallel benchmark (or a page that fires concurrent
fetches) collapses to serial.

**Change:** Build a multi-thread runtime with a small, bounded worker count
(e.g. `worker_threads(2..=num_cpus)`) in the guest, or — to keep the "one
generation, bounded threads" property — a `new_multi_thread` runtime with
`max_blocking_threads(1)`. The runtime is per-generation and `OnceLock`-cached,
so threads are created once per generation and die with the library unload.

**Expected effect:** Throughput through the seam scales **~Nx with cores**
instead of 1x. This is the biggest per-request win and the easiest one.

**Risk:** More threads per generation × several lingering generations = more
OS threads during reloads; bounded worker counts keep this sane. Handlers that
relied on current-thread semantics (rare) should be documented.

**Prove it:** Benchmark 50 concurrent GETs through the seam on a 4-core box;
current code should show ~serial latency, the change should show ~parallel.

### 2.2 Kill base64: pass the body as a raw buffer, not a JSON string
**Where:** `crates/hotreload/src/protocol.rs:204-239` (base64 body serializer),
`guest.rs:144-188` (dispatch over one byte blob), `host.rs:145-150`.

**Problem:** Every request and response body is base64-inflated (+33% bytes),
JSON-escaped, encoded, then decoded on the other side — and the body is copied
along the way (see 2.3). For a 1 MB response that's ~1.33 MB of base64 text
produced, parsed, and copied, twice.

**Change:** Bump the protocol (`PROTOCOL_VERSION = 2`) and extend the dispatch
signature behind it: `hot_reload_dispatch(req_ptr, req_len, body_ptr, body_len)
-> Buffer`, with the JSON envelope carrying only method/uri/headers and the body
passed as a second raw pointer (same ownership contract as the response buffer:
worker allocates, host copies, worker frees). Keep v1 working for old workers —
the version check at `loader.rs:208-220` already negotiates. This preserves the
"no Rust ABI crosses the edge" property completely: it's still plain C pointers
and lengths, and any language can do it (the C header just gains two parameters).

**Expected effect:** Removes +33% wire size and two full passes of base64
codec per direction; on body-heavy requests (uploads, JSON API pages, assets)
**2-4x faster** and much lower allocation churn. Combined with 2.3, the body
goes from ~8 copies to ~2.

**Risk:** Protocol v2 is a real ABI change — the versioned negotiation exists
precisely for this, and the C conformance test (`tests/c_abi.rs`) should grow a
v2 fixture. The `MAX_BODY_BYTES` cap logic moves to the host side for the raw
path.

### 2.3 Stop copying the body half a dozen times
**Where:** `hotreload-axum/src/host.rs:125-150` (`to_bytes` → `body.to_vec()`),
`guest.rs:70-75` (`to_bytes` → `body.to_vec()`), `protocol.rs` (encode/decode).

**Problem:** One response crosses: axum body → `to_bytes` (copy 1) → `to_vec`
(copy 2) → base64 encode (copy 3) → JSON string (copy 4) → guest decode (copy
5) → `Body::from` (move) → handler → … mirrored on the request side. ~8 passes
over every byte.

**Change:** With 2.2's raw-body path, the host can hand axum's `Bytes` directly
to the dispatch pointer (zero copies into the envelope) and the guest can wrap
the returned pointer range in `Body::from(Bytes)`. Without v2, the cheap
interim win is dropping the redundant `to_vec()` calls by having the protocol
accept `Bytes`-backed storage (a `#[serde(with)]` wrapper over `bytes::Bytes`
still serializes identically).

**Expected effect:** Body-heavy request latency **2-3x** lower and dramatically
less allocator pressure; also reduces peak memory during concurrent reloads.

### 2.4 Warm the generation before the first real request
**Where:** `crates/hotreload/src/guest.rs:265-272` (`export_handler!` builds
the handler lazily on first request), `hotreload-axum/src/guest.rs:40-51`
(runtime built lazily on first request).

**Problem:** The first request after a swap pays runtime construction + router
construction + first-touch page faults — often 50-300 ms, right when the
developer refreshes the browser, which reads as "reload is slow".

**Change:** After `reload_from` succeeds, the host fires one synthetic
`GET /__hotreload_warm` dispatch on a background thread (the worker can answer
404 in microseconds; the point is to pay the one-time costs off the critical
path). Make it opt-out via a builder flag.

**Expected effect:** First-request-after-reload latency drops from
"build + warm" to "build"; the perceived reload time matches the build time.

---

## Tier 3 — Small but free wins

### 3.1 Cargo invocation hygiene
**Where:** `builder.rs:104-119`.
- Pass `--offline` when the lockfile exists and the network is not needed
  (saves registry refresh checks; cargo's freshness check is ~100-300 ms of the
  floor per invocation).
- Set `CARGO_TERM_COLOR=never` and keep `--message-format=json` (already done)
  so no ANSI noise is parsed.
- Consider sharing `CARGO_TARGET_DIR` between host and guest when they're in
  one workspace so shared dependencies compile once (docs-level change; the
  builder should accept an optional target dir).

### 3.2 Watcher path-cache and skip-list
**Where:** `watch.rs:119-140`.
- `collect` rebuilds a `BTreeSet<PathBuf>` (allocating every path) on every
  scan; with 1.1's per-file cache the directory listing can be diffed against
  a cached listing instead of reallocating.
- Extend the skip list beyond `target/.git/node_modules` — `dist`, `tmp`,
  `coverage`, `.next`, `__pycache__`-style dirs are common reload-loop noise.
  Make it configurable via the CLI (`--ignore <glob>`, repeatable).

### 3.3 Staged-file garbage collection
**Where:** `loader.rs:301-329`. Staged copies accumulate in
`%TEMP%/hotreload-generations` whenever an old generation lingers (long request
or a leaked `Arc`). With 1.4's hardlinks this mostly evaporates; for the copy
fallback, sweep files older than N hours at startup.

### 3.4 Avoid the `Mutex` on the hot request path
**Where:** `reloader.rs:114-116` — `handle()` locks the state mutex on *every*
request just to clone an `Arc`.
- Replace `Mutex<State>` with `RwLock` (reads dominate) or, better, an
  `AtomicPtr`/`arc-swap`-style current-generation slot so the request path is
  lock-free: load the `Arc<Generation>` atomically, clone, dispatch. The swap
  path stays exclusive. This removes a contended lock from the per-request path
  under concurrency (matters together with 2.1, where concurrency finally
  becomes real).

---

## Suggested landing order (best effort-to-impact ratio)

| # | Change | Files | Expected effect | Effort |
|---|--------|-------|-----------------|--------|
| 1 | Stat-gated hashing (1.1) | watch.rs | 50-200x cheaper scans | S |
| 2 | Hardlink staging (1.4) | loader.rs | stage ~0 ms vs 0.1-2 s | S |
| 3 | Guest multi-thread runtime (2.1) | hotreload-axum/guest.rs | Nx request concurrency | S |
| 4 | Skip unchanged artifact (1.5) | reloader.rs, cli | no-op swaps eliminated | S |
| 5 | Fast profile + linker flags (1.6) | builder.rs | 2-10x rebuild | S-M |
| 6 | xxh3/blake3 hashing (1.3) | watch.rs | 10-50x per byte | S |
| 7 | Event watching + debounce (1.2, 1.7) | watch.rs, cli | detection ~ms, idle CPU ~0 | M |
| 8 | Lock-free generation slot (3.4) | reloader.rs | removes per-request lock | S |
| 9 | Body warmup (2.4) | cli, guest | first-request cost off critical path | S |
| 10 | Protocol v2 raw-body (2.2, 2.3) | protocol.rs, guest.rs, host.rs, header | 2-4x body-heavy requests | M-L |
| 11 | Bind-before-build placeholder (1.8) | cli | time-to-first-byte ~0 | S |
| 12 | Cargo hygiene, skip list, GC (3.1-3.3) | builder.rs, watch.rs, loader.rs | small, free | S |

## Measurement plan (so "order of magnitude" becomes "proven practice")

The tree already benches iron (`crates/iron/benches/`); hotreload needs its own
bench harness before/after each item:

1. **Detection latency:** write-a-file → `wait()` returns, over a 1k/10k-file
   tree, p50/p99.
2. **Idle cost:** CPU-seconds per minute while idle (polling vs events).
3. **Reload wall time:** save → "Swapped generation", split into detect /
   build / stage / load, on a realistic worker (axum + iron deps).
4. **Throughput through the seam:** 50 concurrent GETs, plus a 1 MB-body
   round trip, p50/p99 — before/after 2.1-2.3.
5. **Peak RSS and temp-dir bytes** across 20 reloads — before/after 1.4/3.3.

Each proposal above is independently landable and testable; the existing test
suite (watch semantics, C-ABI conformance, generation load) should pass
unchanged for every item except the protocol v2 work, which needs a new v2
fixture alongside the v1 one.

---

*Analysis based on reading: `HOT_RELOAD.md`, `crates/hotreload/src/{lib,guest,loader,reloader,protocol,builder,watch}.rs`, `crates/hotreload-axum/src/{host,guest}.rs`, `crates/hotreload-cli/src/main.rs`. No files were modified.*
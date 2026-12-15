# iron / `hotreload`: performance specification

**Status:** implementation specification for the iron core author. No iron file is changed by this document.
**Scope:** `crates/hotreload` (protocol, guest, loader, reloader, builder, watch), `crates/hotreload-axum` (host and guest bridge), `crates/hotreload-cli` (dev loop), and the iron request path that the worker runs.
**Goal:** make two numbers much smaller:

1. **save → new code serving.** Today the loop pays a 250 ms poll, a full content scan, `cargo build`, a full copy of the `cdylib`, `dlopen`, and a lazy first request.
2. **cost of one request through the generation boundary.** Today it pays a JSON + base64 envelope (~32 µs for a 4 KiB request + 18 KiB response; 31.2–45.0 µs across runs), several body copies, and one host blocking thread.

**This document merges two reviews.** The first produced the P/R/A/C items; the second proposed a larger list. Duplicates are merged, and five claims from the second review are corrected in §9 with evidence. Each item below is independently landable, has a named proof, and states its risk.

**Rule for every claim:** a number is either measured on this machine and labelled, or marked "target". No proposal is accepted on argument alone.

---

## 0. Executive summary

The reload loop has four cost centres, in the order they hurt:

| # | Cost centre | Where | Current shape | Spec item |
|---|---|---|---|---|
| 1 | Change detection | `watch.rs`, `cli/src/main.rs:87` | poll 250 ms, read and FNV-hash every file under the worker manifest and `src/` | E1, E2, E16, H1 |
| 2 | Build and link | `builder.rs:97-149` | one `cargo build` per change; link is often the dominant term | E8, E10, H2, H3, H8 |
| 3 | Stage and load | `loader.rs:302-330`, `loader.rs:186-250` | full `fs::copy` of the `cdylib`, then `dlopen` + relocations | E3, E4, H3, H9 |
| 4 | Per-request seam | `protocol.rs`, `hotreload-axum/src/host.rs:125-158`, `guest.rs:40-51` | JSON + base64, ~6 full-body passes, `spawn_blocking` per request | E6, E12, E13, H4, H5, H6 |

**What "much faster" means here, as targets to prove:**

| Metric | Measured today | Target | Proved by |
|---|---:|---:|---|
| Codec per 4 KiB request + 18 KiB response | **~32 µs** (31.2–45.0 across three runs) | < 4 µs | `boundary` bench, v1 vs v2 rows |
| Boundary wire for that trip | 30,786 B | < 24,000 B | same bench |
| Body copies per exchange | ~6 | 2 | copy-count test + same bench |
| Save → swap on a 100 MB debug worker | build + ~0.1–2 s stage + load + warm | build + < 20 ms | new reload bench |
| Detection latency after a save | up to 250 ms + scan | < 50 ms | watcher/reload bench |
| Scan cost, 10k watched files | O(bytes) read per tick | < 5 ms steady state | watcher bench |
| Staging a 100 MB artifact | ~50–150 ms copy | < 1 ms | staging microbench |
| Requests through the seam vs plain router | not measured yet | > 0.7× now, > 0.9× after H4+H5 | load bench phase |
| Logging cost at load | **−14.0 to −17.5 % throughput** | within 5 % of logging off | load bench |
| First request after a swap | runtime + router construction, cold state | < 10 ms | reload bench phase |

**Program in three waves:**

* **Wave A — easy, no ABI change** (E1–E18). Mostly one-file changes. This is where the reload loop becomes responsive and the logs stop stealing throughput.
* **Wave B — protocol and ABI** (H4, H5). One version bump, one optional export, dual-stack. This is where the ~32 µs boundary gets a target under 4 µs and the host stops parking a thread per request.
* **Wave C — build and architecture** (H1, H2, H3, H6, H7, H8). These need more design, but they attack the two largest remaining terms: link time and cold generation state.

---

## 1. Measurements

### 1.1 Method

Machine: Windows, x86_64, 12 logical cores, Rust 1.100, `bench` profile (release + thin LTO + one codegen unit). Boundary rows are medians of five rounds; load rows are one run per phase. Three boundary runs on the same machine gave 31.2, 33.5 and 45.0 µs for the same trip, so compare rows within one run only, never across runs. Commands:

```sh
cargo bench -p hotreload-cabi --bench boundary
cargo bench -p iron --bench request
cargo bench -p iron --bench load
```

The new `crates/hotreload/benches/boundary.rs` measures the **real** crate, not a copy. The earlier copied-harness rows are kept only as history and are labelled.

### 1.2 Boundary codec, real crate

Latest idle run (the full log is in `/tmp/bench-boundary-v2.log`):

| Step | Payload | Time | Wire |
|---|---|---:|---:|
| Request encode | 4 KiB body, 10 headers | 3,278 ns | 5,934 B |
| Request decode | same | 3,638 ns | |
| Response encode | 18 KiB body, 8 headers | 18,945 ns | 24,852 B |
| Response decode | same | 12,169 ns | |
| **Trip, timed end to end** | encode + decode both directions | **31.2 µs** | 30,786 B |
| Request GET encode | no body, 6 headers | 292 ns | 308 B |
| Request GET decode | same | 961 ns | |
| Tiny response encode / decode | 11 B body | 138 / 385 ns | 120 B |
| 18 KiB memcpy | reference | 94 ns | |

The earlier idle run measured 3,409 / 3,986 / 16,001 / 11,431 ns and a 33.5 µs trip; the busy run measured 4,533 / 5,132 / 20,481 / 14,849 ns and 45.0 µs if summed. The per-half rows are one run and do not sum exactly to the trip (allocator and cache effects); the `trip` row is the end-to-end number. Do not mix rows from different runs.

The copied harness produced the same wire sizes within 0.4 % (5,928 vs 5,934 B; 24,759 vs 24,852 B), so its payloads were representative. Its timing rows are not comparable across processes and are not used here.

Wire inflation: request 1.45× its body, response 1.35×. Base64 adds 6,144 B to the response alone.

### 1.3 iron request edge

| Row | Time |
|---|---:|
| method parse GET | 2.5 ns |
| normalize path | 44.7 ns |
| header lookup | 11.9 ns |
| response html | 112 ns |
| server request convert | 611 ns |
| server response convert | 260 ns |
| session mint + commit | 543 ns |
| session mint only | 283 ns |
| route helper post_path | 78.5 ns |
| escape_html plain | 564 ns |
| view render_source | 5,089 ns |
| view parse inline | 2,688 ns |
| json response | 1,100 ns |
| static file 64 KiB | 5,032 ns |
| sqlite find one row | 1,128 ns |
| dispatch GET / (prebuilt) | 4,183 ns |
| dispatch GET / (signed in) | 5,416 ns |
| axum plain GET / | 2,177 ns |

### 1.4 Load, whole server

40,000 requests per phase, 8 keep-alive connections, 8 worker threads, 0 errors.

| Workload | req/s | p50 µs | p99 µs | CPU s | CPU/req µs |
|---|---:|---:|---:|---:|---:|
| verbose log | 98,529 | 66.9 | 267.0 | 2.125 | 53.1 |
| terse log | 94,626 | 68.4 | 304.2 | 1.875 | 46.9 |
| logging off | 114,765 | 60.0 | 187.6 | 1.562 | 39.1 |

Logging costs **14.1 %** (verbose) and **17.5 %** (terse) of throughput on this run, and 7–8 µs p50. This is one run on a laptop; the ratio is the point, not the absolute number.

### 1.5 Runtime concurrency probe

Second review claim: "the guest's current-thread runtime serializes all requests."

**False.** One `new_current_thread` runtime shared by four OS threads, each calling `block_on` with a 50 ms timer, finishes in **52.2 ms**, not 200 ms. A 20 ms version finishes in 30.9 ms because Windows timer granularity is ~15.6 ms, not because of serialization. Futures run on the calling thread; the shared runtime does not serialize handlers.

The real per-request cost is the host's `spawn_blocking` hop and the envelope, not the guest scheduler. H5 still matters for a different reason: one parked host thread per in-flight request and no backpressure.

### 1.6 What is not measured yet

* Reload wall time split by detect / build / stage / load / warm. This needs the new reload bench in §8.
* Throughput of requests **through** `HotReload` versus the same router directly. The existing load bench bypasses the seam.
* `dlopen` and relocation time for a realistic 100 MB debug worker.
* RSS and temp-dir growth across 20 reloads.

Every hard item below names the benchmark that must exist before its gain can be claimed.

---

## 2. Cost model of one reload

| Term | Current mechanism | Anchor | Item |
|---|---|---|---|
| Detect | sleep 250 ms, then `collect` + `fs::read` + byte FNV of every file under `Cargo.toml` and `src/` | 250 ms floor; scan cost grows with source bytes; custom `--watch` can widen it to a whole tree | E1, E2, E16, H1 |
| Cargo | process spawn, manifest parse, fingerprint check, then incremental build | ~100–300 ms floor even for "nothing changed"; codegen and link on top | H8, E10 |
| Link | static link of the whole dependency graph into one `cdylib` | often 40–70 % of an incremental build; artifact size follows | H2, H3, E8 |
| Stage | `fs::copy` into `%TEMP%/hotreload-generations` | O(artifact bytes), 50–150 ms for 100 MB | E3 |
| Load | `Library::new`, 4 symbol lookups, ABI/protocol probes | `dlopen` + relocations + page faults | H3, H9 |
| Warm | none: first request constructs runtime, router, state | 50–300 ms, paid on the refresh the developer watches | E5 |
| Swap | mutex replace, old `Arc` dropped after lock | ~tens of ns; **load happens outside the lock** (already correct) | — |

The current code loads the new library **before** taking the state lock (`reloader.rs:97-111`), so requests never wait for `dlopen`. Keep that property in every change.

---

## 3. Invariants

Every item must preserve these. They are the review checklist.

1. **The C ABI stays byte-oriented.** No Rust type, trait object, `String` or `Vec` crosses the boundary. New capabilities are optional symbols looked up with `library.get`; a missing symbol is not an error.
2. **The protocol is versioned.** v1 workers keep working. A host speaks both versions; a worker exports the version it speaks.
3. **A request pins its generation.** A request clones `Arc<Generation>` before dispatch. Unload happens only after the last clone is dropped. `hot_reload_shutdown` runs after that.
4. **A failed build or load leaves the old generation serving.** No partial swap, no half-initialised worker.
5. **Wire limits hold.** `MAX_BODY_BYTES` is enforced before allocation on both sides; a too-large body is a response status, not a panic.
6. **The host owns the listener, runtime, sessions and infrastructure.** A reload must not drop a connection or a DB pool.
7. **This is not a sandbox.** A panicking handler becomes a status; malicious code is out of scope. Say so in the docs.
8. **No new required dependency.** Event watching and faster hashing are optional features; the default build stays dependency-free.
9. **Same-toolchain rule for dynamic dependencies (H2).** A worker linked against dependency dylibs must use the same rustc and std as those dylibs.
10. **Every number has a command.** A PR that claims a gain links the before/after output of a named bench on one machine.

---

## 4. Programme overview

Effort: S ≤ half a day, M ≤ 3 days, L > 3 days. "Risk" is implementation risk, not runtime risk. "Proof" is the check that must land with the change.

| ID | Change | Expected gain | Effort | Risk | Order of magnitude | Proof |
|---|---|---|---|---|---|---|
| E1 | Stat-gated scan with recent-mtime rehash | scan reads only changed files; 10–100× less I/O | S | Low | **Yes** on big trees | watcher bench, existing tests |
| E2 | Settled wait + single-flight + stale-build drop | one build per save burst; no stale swap | S | Low | No | reload bench |
| E3 | Hard-link staging, copy fallback | stage 50–150 ms → ~0 | S | Low | **Yes** | staging microbench |
| E4 | Skip load when artifact bytes unchanged | no-op saves do not swap | S | Low | No | reload bench |
| E5 | Warm at load; shutdown hook | first request fast; no leaked runtime | S | Low | No | first-request bench |
| E6 | Empty-body fast path + `Bytes` bodies | ~1–2 µs per GET; fewer copies | S | Low | No | request bench |
| E7 | Host-owned routes (assets, health) | 10–100× for those routes | S | Low | **Per route** | load/route bench |
| E8 | Fast dev profile: debuginfo 1, lld/mold, split debug | 2–10× link time; smaller artifact | S–M | Low | **Yes** | reload bench |
| E9 | Bind listener before the first build | TTFB ~0 while building | S | Low | No | manual + test |
| E10 | Cargo hygiene (`--offline`, shared target dir) | ~100–300 ms per invocation | S | Low | No | reload bench |
| E11 | Staged-file GC | temp dir bounded | S | Low | — | 20-reload test |
| E12 | Logging sink: channel + batched writer | +14–17 % throughput at load | S | Low | No | load bench |
| E13 | Lazy session mint + touch window | removes a write lock per anonymous GET | S | Medium | No | load bench |
| E14 | `normalize_path` → `Cow` | −1 alloc, ~40 ns/request | S | Low | No | request bench |
| E15 | Dev view cache + `render_into` | dev renders 2–5× | M | Low | No | request bench |
| E16 | Optional OS-event watching with debounce | detect ~5–20 ms, idle CPU ~0 | M | Medium | **Yes** | watcher bench |
| E17 | Optional SIMD hash (xxh3/blake3) | 10–50× per hashed byte | S | Low | No | watcher bench |
| E18 | Lock-free current-generation slot | removes a contended lock | S | Low | No | profile first |
| H1 | Dep-info-exact watch set | scan only build inputs, including `include_str!` | M | Medium | **Yes** at scale | 10k-file bench, correctness test |
| H2 | Thin worker with dynamic dependency dylibs | link 2–10× faster; artifact 5–50× smaller | L | High | **Yes** | reload bench + size |
| H3 | Split debug info, stripped load image, visibility | stage + `dlopen` 2–5× cheaper | M | Medium | **Yes** | load bench |
| H4 | Protocol v2: binary frame, raw body, generation-pinned output | 31.2 µs → < 4 µs target; copies 6 → 2 | L | Medium | **Yes, if measured** | boundary bench |
| H5 | Async completion ABI + fixed worker pool | removes the blocking-pool hop; bounds threads | L | High | No claim until measured | seam load bench |
| H6 | Route manifest + host EARLY routing | assets, 404, HEAD, OPTIONS stop crossing | M | Medium | **Yes, per route** | route bench |
| H7 | State snapshot + host-owned infrastructure | app state survives; no cold pool per swap | L | High | **Yes** with app hooks | reload + first-request bench |
| H8 | rustc fast path from a cargo oracle | removes cargo's 100–300 ms floor | L | High | **Yes** | reload bench |
| H9 | Stream cargo JSON; load and warm off-thread; prefetch | hides 10–50 ms of staging/load | M | Medium | No | reload bench |
The iron-core companions (logging, sessions, path normalization, view rendering) are E12–E15; they are not listed twice.

**How the second review maps onto this programme (so nothing is lost in the merge):**

| Second review | Here | Second review | Here |
|---|---|---|---|
| 1.1 stat-gated hashing | E1 | 2.1 guest runtime serializes | rejected, §9.1; H5 for backpressure |
| 1.2 OS events | E16 | 2.2 base64 raw body | H4 |
| 1.3 SIMD hashing | E17 | 2.3 body copies | E6, H4 |
| 1.4 hardlink staging | E3 | 2.4 warm on load | E5 |
| 1.5 unchanged artifact | E4 | 3.1 cargo hygiene | E10 |
| 1.6 fast profile/linker | E8 | 3.2 skip list | E1 |
| 1.7 debounce | E2 | 3.3 staged GC | E11 |
| 1.8 bind before build | E9 | 3.4 mutex/RwLock | E18 (parked) |

**Rank by value per day of work:** E1, E3, E12, E13, E2, E5, E4, E8, E6, H4, H5, H1, H3, H2, H6, H7, H8.

---

# Part A — Easy programme (Wave A)

Each item is independently landable. None changes the C ABI. Except H4/H5, every item in this document is optional at the call site.

## E1. Stat-gated scan with a recent-mtime safety window

**Where:** `watch.rs:38-50` (`Fingerprint::mix`), `watch.rs:90-100` (`scan`), `watch.rs:119-140` (`collect`), `cli/src/main.rs:87`.

**Current:** every poll reads the full contents of every file under the worker manifest and `src/`, and hashes it byte by byte. The default scope is narrower than a whole repository, but it is still O(source bytes) per 250 ms, and a custom `--watch` can point at a whole tree. Scanning competes with cargo for page cache and burns a core while the developer reads code.

**Change:** cache one stamp and one content hash per path.

```rust
#[derive(Clone, Copy, PartialEq, Eq)]
struct Stamp {
    len: u64,
    modified: Option<SystemTime>,
    #[cfg(unix)] inode: u64,
    #[cfg(unix)] changed: i64,          // ctime: a write changes it, and a user cannot set it back
    #[cfg(windows)] file_index: Option<u64>,
    #[cfg(windows)] changed: Option<u64>, // change time via the file information API, when available
}

pub struct Watcher {
    paths: Vec<PathBuf>,
    last: Fingerprint,
    stamps: HashMap<PathBuf, (Stamp, u64)>,
    listing: Vec<PathBuf>,          // reused, not reallocated per scan
}
```

Rules:

* `scan(&mut self)`: collect the path set, stat every path, and read/hash only when the stamp differs from the cache.
* **Recent window:** if `modified` is within the last 2 seconds, re-hash even when the stamp is equal. On Unix, `ctime` is the stronger guard: a write updates it, and `utimensat` cannot restore it. On Windows, the change time is read through `GetFileInformationByHandleEx` when available; otherwise the 2 s window is the guard.
* **Residual window:** on Windows, a same-size rewrite that also restores `mtime` and is older than 2 s can be missed. Say this in `HOT_RELOAD.md`; do not call the rule a preserved guarantee. A deliberate mtime restore is rare, and Unix does not have the hole.
* Derive the `Fingerprint` from the cached hashes, sorted by path, so directory order still does not matter.
* Drop cache entries whose paths disappeared; a re-created path is a change.
* Extend the skip list from `target | .git | node_modules` to `.hotreload`, `dist`, `tmp`, `coverage`, `.next`, `.cache`, and make it configurable with repeatable `--ignore <glob>`.
* Reuse the path listing buffer instead of building a fresh `BTreeSet<PathBuf>` every tick.

**Compatibility:** `scan(&self)` is public. Make it `&mut self` (the crate is 0.1 and `wait` already takes `&mut self`), or keep `&self` with a `Mutex<HashMap>` and document the lock. Prefer `&mut self`.

**Gain:** steady-state scan becomes one stat per file instead of one read plus a byte loop per file. On a 10k-file tree this is the difference between tens of milliseconds and a few milliseconds; on the default `src/` scope it is smaller but still removes all idle I/O.

**Risk:** the recent window is the only guard on platforms without a change time. Keep the existing same-size test and add two tests: (a) write **different bytes of the same length**, restore `mtime`, assert the fingerprint changes inside the window; (b) do the same with an old `mtime` and assert Unix `ctime` still catches it. Never assert that identical bytes change the fingerprint — they must not.

**Proof:** a watcher bench over synthetic 1k and 10k file trees, `scan` p50/p99 before and after; the four existing watch tests unchanged plus the new mtime test.

## E2. Settled wait, single-flight build, stale-build rejection

**Where:** `watch.rs:106-116`, `cli/src/main.rs:81-107`.

**Current:** `wait` returns on the first differing scan, so an editor save burst (`write`, `rename`, format-on-save, `cargo fmt` touching several files) can start several builds. A build that finishes after the tree changed again is still swapped.

**Change:**

1. Add `wait_settled(poll, quiet)`. Poll at 16 ms; after the first difference, wait until the fingerprint has not moved for `quiet` (50 ms), then return it.
2. In the CLI, keep one build in flight. A change during a build sets `dirty = true`; when the build finishes, one follow-up build runs, not one per save.
3. Split `reloader.reload_from` into `load_from` (validate, no publish) and `swap(candidate)`. After the build, take a fresh fingerprint; if it differs from the one the build started with, drop the candidate and rebuild. Never publish a generation that is already stale.

```rust
pub fn wait_settled(&mut self, poll: Duration, quiet: Duration) -> Fingerprint {
    let mut pending: Option<(Fingerprint, Instant)> = None;
    loop {
        std::thread::sleep(poll.max(Duration::from_millis(1)));
        let next = self.scan();
        if next != self.last {
            self.last = next;
            pending = Some((next, Instant::now()));
        }
        if let Some((value, when)) = pending {
            if when.elapsed() >= quiet {
                return value;
            }
        }
    }
}
```

**Gain:** fewer cargo invocations and no wasted swap. Detection latency becomes ~poll + quiet (about 66 ms) instead of 250 ms.

**Risk:** a build result is discarded if the tree moved. That is correct but slower for a rapid typist; keep the quiet window short and configurable.

**Proof:** reload bench with a 10-file burst; assert exactly one build and one swap. Unit test `wait_settled` with a delayed second write.

## E3. Hard-link staging with an explicit copy fallback

**Where:** `loader.rs:302-330` (`stage`), `fs::copy` at line 327; `Generation::load_staged` at 160-180.

**Current:** every reload copies the artifact into `%TEMP%/hotreload-generations`. A debug `cdylib` that statically links the graph is 100–500 MB on Linux and tens of MB on Windows; the copy is pure I/O, doubles page-cache pressure, and leaves temp files to clean up.

**Change:** create one directory entry instead of a byte copy.

```rust
fn stage(source: &Path) -> Result<PathBuf, LoadError> {
    let staged = unique_path(source);
    match fs::hard_link(source, &staged) {
        Ok(()) => Ok(staged),
        Err(_) => { fs::copy(source, &staged).map_err(LoadError::Stage)?; Ok(staged) }
    }
}
```

Rules:

* Stage next to the artifact (for example `<artifact_dir>/.hotreload/`) first, and use the system temp only as a fallback. Same volume is what makes the hard link legal.
* Cargo's linker writes a new file and renames it over the artifact path, so the staged inode keeps the bytes that were loaded. The old generation stays complete.
* **`--library` mode must copy, not link.** An external build can rewrite the artifact in place, and a hard link would mutate the loaded image under the process. Make the mode explicit in `stage()`: cargo mode may link, external `--library` mode copies only.
* A reflink (`FICLONE` / ReFS block clone) is the safer same-cost fallback when available; keep the copy as the last resort.
* Keep the existing `Drop` removal of the staged path.

**Gain:** staging drops from O(artifact bytes) to one metadata operation. For a 100 MB artifact this is 50–150 ms of wall time and one fewer full copy in cache and on disk.

**Risk:** only the in-place-rewrite case above. The mode split and an optional size/hash check after linking close it.

**Proof:** a staging microbench with a 100 MB file; assert < 1 ms with the link and unchanged content; a two-generation reload test that loads both and drops the first.

## E4. Skip the load when the artifact bytes did not change

**Where:** `loader.rs` (new `fingerprint_artifact`), `reloader.rs:97-111`, `cli/src/main.rs`.

**Current:** every fingerprint change runs a full build and swap even when the rebuilt artifact is byte-identical (comments, formatting, an external builder that rewrites the same bytes). A swap constructs fresh state for nothing.

**Change:** after the build, hash the artifact (reuse the watcher hash; xxh3 when E17 lands) and store it with the current state. If the hash equals the loaded generation's hash, print `artifact unchanged; no swap` and skip `load_from`.

**Gain:** removes the whole stage/load/warm path for no-op saves. On a format-on-save editor this is common.

**Risk:** none semantic; the generation would have been equivalent. Guard against a hash collision by also comparing length.

**Proof:** reload bench with a comment-only edit; assert zero swaps and unchanged first-request latency.

## E5. Warm the generation at load; shut it down before unload

**Where:** `hotreload/src/guest.rs:265-272` (`export_handler!` lazy `OnceLock`), `hotreload-axum/src/guest.rs:40-51` (lazy runtime), `loader.rs:186-250`, `Generation::drop`.

**Current:** the runtime, router and handler are built on the first request after a swap, which is exactly the request the developer refreshes to check the change. A `OnceLock` in a `cdylib` never drops its runtime: the mapping is unmapped with a live I/O driver and timer state.

**Change:** two optional exports.

```c
/* 0 = ready; non-zero = the generation refused to initialise. */
int32_t hot_reload_warm(void);
/* Called once, after the last request, before the library unloads. */
void hot_reload_shutdown(void);
```

* `export_handler!` implements warm as `__hotreload_handler(); 0`, inside `catch_unwind`.
* `Generation::load` calls warm after the ABI and protocol checks. A non-zero status rejects the generation and keeps the old one serving.
* The guest keeps `Mutex<Option<GuestState>>` (handler + runtime) instead of two independent `OnceLock`s. Shutdown takes both out and calls `Runtime::shutdown_timeout`.
* `Generation::drop` calls shutdown after the last `Arc` is gone and before `library.take()`. `Runtime::shutdown_timeout` panics when called from inside a runtime, and the last `Arc` can drop on a Tokio worker; hand the shutdown to a dedicated thread and join it with a timeout. Never call it from a handler.

**Gain:** first request after a swap no longer pays runtime/router/state construction. Correctness: no runtime outlives its image.

**Risk:** warm itself can be slow (DB pool ping, template load). Keep it bounded; if it exceeds the build budget, make it opt-out and document why the first request pays it.

**Proof:** reload bench phase "first request after swap", p50 before/after; a 20-reload RSS/thread-count test that proves no runtime leaks.

## E6. Empty-body fast path and `Bytes` bodies

**Where:** `hotreload-axum/src/host.rs:125-150`, `guest.rs:60-75`, `loader.rs:255-285`.

**Current:** a bodyless GET still walks the body stream in `to_bytes`, then copies the resulting `Bytes` into `Vec`, then serializes it into JSON/base64. The guest repeats the copy after decode.

**Change:**

```rust
let body = match body.size_hint().exact() {
    Some(0) => Bytes::new(),
    _ => to_bytes(body, MAX_BODY_BYTES).await?,
};
```

Use `Bytes` in the envelope (`#[serde(with = "base64_body")]` can serialize `&[u8]`), write it directly into the v2 frame, and turn the decoded slice into `Body::from(Bytes)` once. Do not call `to_vec()` before a move or a serialize.

**Gain:** two redundant copies of every body, about 0.19 µs for 18 KiB (measured memcpy 94 ns) plus allocator traffic; the empty path removes the stream machinery for the most common request.

**Risk:** public `protocol::Request::body` type changes from `Vec<u8>` to `Bytes`; the crate is 0.1, and `Bytes` is already in the tree through axum. Add it as an explicit dependency.

**Proof:** boundary bench rows for GET and 4 KiB; request bench unchanged except the removed copies.

## E7. Keep host-owned routes out of the boundary

**Where:** `hotreload-axum/src/host.rs:72-80` (`into_router`), examples.

Add a documented helper and example that merge host routes before the live fallback:

```rust
let app = HotReload::new(reloader).into_router_with(|router| {
    router
        .route("/health", get(|| async { "ok" }))
        .nest_service("/assets", ServeDir::new("public"))
});
```

Every asset, favicon, source map and health check served by the host skips the ~32 µs envelope and the worker entirely. In a browser page load, static requests outnumber HTML requests; this is often the largest user-visible win per line of code.

**Proof:** route bench: 1,000 requests to `/assets/app.css` through the fallback vs host route.

## E8. Fast dev profile: less debug info, faster linker, split debug

**Where:** `builder.rs:14-22` (`Profile`), `builder.rs:97-149` (`build`), example `Cargo.toml`s, `HOT_RELOAD.md`.

**Current:** `Profile` is only `Dev`/`Release`; the dev cdylib carries default full debug info; the linker is the platform default. Link time is often 40–70 % of an incremental build, and artifact size drives E3/H3.

**Change:** add `Profile::Fast` (or a `fast: bool` builder option) that sets, for the child cargo only:

* `CARGO_ENCODED_RUSTFLAGS` with `-Cdebuginfo=1` (line tables) and, on Linux, `-Clink-arg=-fuse-ld=lld` or `mold` when the linker is present; on Windows MSVC, `/DEBUG:FASTLINK` or `lld-link`.
* `-Csplit-debuginfo=unpacked` on Linux (macOS uses `packed`/dSYM) so the loaded `.so` has no DWARF; keep the `.dwp`/`.dSYM` beside it for the debugger.
* Do **not** change `opt-level` or codegen units; the workspace owns those (`Cargo.toml:67-72` already sets dev opt-level 1 and deps 2).

Offer the same flags as a commented `.cargo/config.toml` snippet in the docs, so applications opt in without the builder mutating global state.

**Gain:** 2–10× link time is routine on medium workers; artifact size falls by the debug-info share, which makes staging, `dlopen` and page faults cheaper.

**Risk:** panics still produce line numbers with `debuginfo=1`; full variable inspection needs the split sidecar. If the linker is absent, fall back to the platform default with a printed hint.

**Proof:** reload bench, `build` and `link` phases, default vs fast, on the example worker. Report artifact bytes.

## E9. Bind the listener before the first build finishes

**Where:** `cli/src/main.rs:32-77`.

**Current:** `builder.build()?` and `Reloader::open` run before `TcpListener::bind`, so the first load can take many seconds of connection-refused.

**Change:** construct a source that starts in `Pending` and returns `503 Service Unavailable` with `Retry-After: 1` for every request. Bind and serve immediately; spawn the build; when the first generation loads, swap the state. `HotReload` holds `Arc<LiveSource>`, and `LiveSource.state` is a `RwLock<SourceState>` (or `ArcSwap`); `set_ready` replaces it. The `GenerationSource` trait already exists for this.

```rust
enum LiveSource {
    Pending,
    Ready(Arc<Reloader>),
    Failed(String),
}
```

Handle `Pending` in `HotReloadService::call` without `spawn_blocking`. Keep the API additive: `HotReload::from_live_source(Arc<dyn GenerationSource>)`.

**Gain:** time-to-first-byte is ~0; the developer sees a clear "building" page instead of a refused connection.

**Risk:** two source implementations to keep in sync. Keep the pending response minimal and tested.

**Proof:** CLI integration test: start with a deliberately slow build, assert the port answers 503 before the artifact exists, then 200 after.

## E10. Cargo invocation hygiene

**Where:** `builder.rs:97-149`.

* Add `--offline` when `Cargo.lock` exists and `HOTRELOAD_ONLINE` is unset. If cargo fails because a dependency is missing from the cache, retry once without it and print why.
* Set `CARGO_TERM_COLOR=never`; keep `--message-format=json`.
* Add an optional `--target-dir` so host and worker can share a target directory in one workspace.
* Do not add `--locked`; a developer adding a dependency must not be blocked.

**Gain:** removes registry refresh work from each build (claim: 100–300 ms; measure a no-op build with and without).

**Proof:** reload bench, cargo phase, warm cache, three runs each.

## E11. Staged-file garbage collection

**Where:** `loader.rs:302-330`.

Staged files accumulate when a process is killed or an old generation lingers. On `Reloader::open`, sweep `%TEMP%/hotreload-generations` for files matching the crate's naming pattern older than 24 hours; ignore errors. Hard links make this cheap, but the copy fallback still needs it. Never delete a file that is currently loaded (record staged paths in a registry; only sweep files not in it and older than the threshold).

**Proof:** create old and fresh fixtures; assert only the old one is removed.

## E12. Logging: channel sink, batched writer, no per-request flush

**Where:** `crates/iron/src/logging.rs:437-462`.

**Current:** each request formats into a per-request `Mutex<Vec<u8>>`, takes the process-wide stdout lock, writes and **flushes**. That is a syscall per request and a global serialization point. The load bench shows 14.1–17.5 % throughput cost.

**Change:** format into a thread-local `String`, send the completed line over a bounded channel (non-blocking with a drop counter when full), and run one writer thread with a 64 KiB `BufWriter`, flushing every 50 ms or when idle. Keep `IRON_LOG_SYNC=1` for tests and CLIs that need immediate lines, and keep `RequestLog::render()` unchanged.

**Gain:** target within 5 % of logging-off throughput, instead of 17.5 % below.

**Risk:** a bounded channel can drop lines under extreme load; count and report drops. Do not block the request path on logging.

**Proof:** load bench, terse and verbose phases, before/after on one machine.

## E13. Lazy session mint and a touch window

**Where:** `crates/iron/src/session.rs:652` (`load`), commit path, `csrf_token`.

**Current:** every request without a valid cookie inserts a new session: UUID, shard write lock, `now_unix()`. On a dev server every browser fetch, prefetch and bot creates a session that lives until the sweep.

**Change:**

* `load()` marks `created = true` but does not insert.
* `commit()` inserts only when the session is actually used: `dirty`, a flash message, a CSRF token handed out, or a login. Otherwise no `Set-Cookie`.
* `csrf_token()` marks the session `must_persist`; a token that is not stored cannot be validated later.
* Skip the `last_seen` write when `now - last_seen < 60 s`; the idle timeout is hours, so the slack is invisible.

**Gain:** removes an insert plus a write lock from anonymous GETs; session memory becomes proportional to real sessions.

**Risk:** semantics change: a read-only request no longer gets a session cookie. Document it; keep a config flag for applications that rely on a session per visit.

**Proof:** load bench anonymous phase (session count, lock waits) and a test for CSRF persistence.

## E14. `normalize_path` returns `Cow`

**Where:** `crates/iron/src/http.rs:1237`.

Return `Cow<'_, str>`; the common `/posts/1` path is already normal, so it borrows. Only whitespace, missing leading slash, `//` or a trailing slash need the owned slow path. Bench row `normalize path` exists (44.7 ns today); target is a borrowed return with no allocation.

**Risk:** public signature change; `Cow` derefs to `str`, so most call sites compile unchanged. iron is pre-1.0.

## E15. Dev view cache and allocation-light rendering

**Where:** `crates/iron/src/view/mod.rs:298-310`, `view/engine.rs`.

* Cache parsed templates in dev, keyed by `(len, mtime)`; one stat plus a short lock per render instead of a read and parse. Edits still appear on the next request; `clear_cache()` remains the escape hatch.
* Make `engine::display()` return `Cow<'_, str>` and add `Template::render_into(&self, out: &mut String, …)`; a page with 40 interpolations does one growth instead of 40 allocations.

**Gain:** dev `view render_source` 5.1 µs today; target 2–5× lower. `render_source static` (249 ns) shows the floor.

**Proof:** request bench rows `view render_source`, `view parse inline`; new row for a 40-interpolation page.

## E16. Optional OS-event watching with debounce (feature `events`)

**Where:** `watch.rs`, `cli/src/main.rs:87`.

Add a `notify`-based backend behind an off-by-default feature. Events are a **hint**: on the first event, open a 75 ms debounce window, then take one E1 scan; that scan remains the source of truth. Keep a 2 s safety poll so a missed event degrades to polling, never to "never reload". Map the debounced scan to the same `wait_settled` result so the CLI does not care which backend ran.

**Gain:** detection ~5–20 ms instead of up to 250 ms, and idle CPU near zero.

**Risk:** platform differences (FSEvents coalescing, inotify watch limits, network drives). The fallback and safety poll are the mitigation. Tests use the polling backend; add one event-backend test per OS in CI where available.

**Proof:** watcher bench: time from write to `wait_settled` return, p50/p99, polling vs events.

## E17. Optional SIMD content hash (feature `fast-hash`)

**Where:** `watch.rs:53-58` (`feed`).

FNV-1a is a scalar byte loop. Behind an off-by-default feature, use `xxh3` (`twox-hash`) or `blake3`; the fingerprint is internal, only equality matters, and nothing persists it. Keep FNV as the dependency-free default.

**Gain:** 10–50× per hashed byte. After E1 only changed files are hashed, so this matters most for the initial scan and a large single-file edit.

**Risk:** a new optional dependency; feature-gate it exactly like E16.

## E18. Lock-free current-generation slot (only after a profile)

**Where:** `reloader.rs:62-68` (`current`), `reloader.rs:114-116` (`handle`).

`current()` takes an uncontended `Mutex` and clones an `Arc` on every request: tens of nanoseconds, invisible next to the ~32 µs boundary. Replace with `arc-swap` or an `AtomicPtr` only if a profile at high connection count shows contention. Do not spend review time before H4/H5.

---

# Part B — The boundary: protocol v2 and async completion (Wave B)

This is the detailed design for H4 and H5. These two items share one version negotiation and one life-cycle model, so they land together behind `PROTOCOL_VERSION = 2`.

## B.0 Why the current seam costs ~32 µs

For a 4 KiB request and an 18 KiB response:

| Pass | Request | Response |
|---|---|---|
| axum `Bytes` → `to_vec` | 1 | — |
| JSON string escape | — | 1 |
| base64 encode | 1 | 1 |
| write into envelope `Vec` | 1 | 1 |
| decode base64 | 1 | 1 |
| JSON parse into `String`/`Vec` | 1 | 1 |
| body `Vec` → `Body` | 1 | 1 |

Measured in the latest run: encode 3.3 + 18.9 µs, decode 3.6 + 12.2 µs. Base64 accounts for most of it; JSON escaping and the extra copies account for the rest. The bodies themselves are 22 KiB, and a plain 18 KiB memcpy measures 94 ns, so the codec is ~330× the cost of moving the bytes.

Protocol v2 removes base64, removes JSON, and wraps the response body in a host-side `Bytes` that pins the worker's frame. What remains: one copy of the request body into the guest request, one copy of the response body into the response frame by the worker.

## B.1 Frame format

All integers little-endian. A v2 request is a pair of host-owned pointers (head, body); a frame wraps one response. The head is binary, not JSON. Bodies are raw bytes and are never escaped.

```
offset  size  field
0       4     magic      0x324D5249  "IRM2"
4       2     ver        2 (wire version)
6       2     flags      bit0 = body follows head in the same allocation
8       2     http       HTTP status (response frames only; 0 on a request)
10      2     reserved   zero
12      4     head_len   bytes of head, unpadded
16      8     body_len   raw body bytes
24      8     total_len  32 + head_len + pad + body_len
32      ...   head
        pad   to 8-byte alignment (0-7 bytes, zeroed)
        ...   body
```

`total_len` must equal `32 + head_len + pad_to_8(head_len) + body_len`; any other value is rejected. Limits: `head_len <= 64 KiB`, `body_len <= MAX_BODY_BYTES` (32 MiB, the existing constant), header count `<= 100`, name `<= 256 B`, value `<= 16 KiB`.

Request head layout:

```
u16 method_len,  method bytes         ("GET", "POST", ...)
u32 uri_len,     uri bytes            (path + query, as received)
u16 header_count
  repeat: u16 name_len,  name bytes
          u32 value_len, value bytes
```

Response head layout: the frame's `http` field carries the status, so the head is only the header list:

```
u16 header_count
  repeat: u16 name_len,  name bytes
          u32 value_len, value bytes
```

The host knows which layout to parse from the call context (it sent a request; it received a response). Do not infer it from the frame.

Names are lowercased on encode. Values keep their bytes. The host and guest apply their existing text rules to them; v2 itself never rejects a value for not being UTF-8, and no header can make the frame unparsable. Unknown methods are allowed; the guest's method parser decides.

Why binary: a head is 6–12 fields of short strings. A length-prefixed parser is a few hundred nanoseconds with bounds checks, and it cannot allocate for escaping. `tinyjson` remains in the crate for v1 and for logging; v2 does not use it.

## B.2 ABI

Add one optional v2 export (it reuses the existing `hot_reload_free`). A v1 worker lacks it; the loader falls back without error.

```c
/* hot_reload_buffer_t is already defined in hotreload.h. */
hot_reload_buffer_t hot_reload_dispatch_v2(const uint8_t* head, size_t head_len,
                                           const uint8_t* body, size_t body_len);
```

Why two pointers instead of one frame for the request: the host already has the body in an axum `Bytes`. Passing it by pointer removes a host-side copy and the whole request frame allocation. The worker copies the body once into the `Request` it hands to iron, because iron's request body is `Vec<u8>`.

The return value reuses the v1 `hot_reload_buffer_t`: `status` is 0 on success, 1 for a bad head, 2 for a panic caught at the boundary, 3 for a failed response, 4 for a body over the cap. On failure `ptr` is null. The host maps 1 → 400, 4 → 413, and 2/3 → 500. The guest never unwinds across the ABI. The allocation is released by the existing `hot_reload_free`, so there is no second allocator contract to get wrong.

The existing v1 symbols stay exported and unchanged. The C header (`hotreload.h`) gains the constants and prototypes; a C program compiled against the new header still runs against a v1 library because it must probe `hot_reload_protocol` first. Bump `protocol::PROTOCOL_VERSION` to 2 in the same PR.

The code blocks in Part B are interface sketches, not drop-in code. The ownership rules and the frame layout are the contract; the author writes the Rust around them.

## B.3 Host side: build the request, own the response

```rust
// hotreload-axum/src/host.rs
let body = match body.size_hint().exact() {
    Some(0) => Bytes::new(),
    _ => to_bytes(body, MAX_BODY_BYTES).await?,
};
let head = encode_head(method.as_str(), uri.to_string(), headers); // Vec<u8>, reused buffer
// `Buffer` gains `body_range()` and `http_status()` accessors for v2 frames.
let frame = gen.dispatch_v2(&head, &body)?;                        // no host frame, no base64
let body_range = frame.body_range();
let http_status = frame.http_status();
let owner = FrameOwner { frame, library: gen.clone() };
let bytes = Bytes::from_owner(owner).slice(body_range);            // zero copy
Ok(Response::builder().status(http_status).body(Body::from(bytes))?)
```

`FrameOwner` is the safety-critical piece:

```rust
struct FrameOwner {
    frame: Buffer,
    gen: Arc<Generation>,   // pins the library so free() stays callable
}
impl AsRef<[u8]> for FrameOwner { fn as_ref(&self) -> &[u8] { unsafe { self.frame.bytes() } } }
// SAFETY: the owner is the only dereferencer; clones of the `Bytes` share it,
// and the raw pointer is freed exactly once in `drop`, after the last clone.
unsafe impl Send for FrameOwner {}
unsafe impl Sync for FrameOwner {}
impl Drop for FrameOwner {
    fn drop(&mut self) {
        self.gen.release_buffer(self.frame); // calls the worker's hot_reload_free
        // gen drops last: unload waits for this response
    }
}
```

`Generation::release_buffer` is the public wrapper over its stored free pointer; the fields stay private. `Generation` must be `Send + Sync` for this owner to cross axum tasks; add a compile-time assertion for both `Generation` and `FrameOwner`.

Consequences, stated plainly:

* A response body keeps its generation alive. That is correct: the bytes live in that image. The unload happens after the last response, not at swap time.
* A slow streaming response is not supported by this path. If the handler returns a stream, the host must buffer it before the frame is built (v1 already buffers). Do not hold a frame across an unbounded stream.
* `hot_reload_free` is the only releaser and it must be called on the same allocator that produced the frame; it is the worker's, hence the pinned `Arc`.
* The host may copy the frame if it needs to detach from the library (for example to cache a response). Default is no copy.

## B.4 Guest side: one allocation, one body copy

```rust
#[no_mangle]
pub unsafe extern "C" fn hot_reload_dispatch_v2(
    head: *const u8, head_len: usize, body: *const u8, body_len: usize,
) -> Buffer {
    let result = catch_unwind(|| {
        let head = slice::from_raw_parts(head, head_len);
        let body = slice::from_raw_parts(body, body_len);
        let req = parse_head(head)?;          // method, uri, headers
        let req = Request { body: body.to_vec(), ..req }; // the one copy
        let res = dispatch(req);               // existing router
        encode_frame(res)                      // head + body copied once into one Vec
    });
    match result {
        Ok(Ok(frame)) => frame,               // Buffer::from_vec, status 0
        Ok(Err(code)) => Buffer::empty(code),
        Err(_) => Buffer::empty(STATUS_PANIC),
    }
}
```

`encode_frame` reserves `32 + head.len() + body.len()` once, writes the header, head, padding and body. No intermediate `String`.

This is also why H4 does not change `iron::Request::body` from `Vec<u8>`: the bytes are in host memory during the call, and a `Bytes` in the worker would still have to copy them across the C ABI (or borrow memory it does not own). The copy is inherent to the seam; the envelope copies are not.

## B.5 Version negotiation and compatibility

1. Loader reads `hot_reload_protocol` (already done at `loader.rs:208-220`). **Change the equality check to `1..=PROTOCOL_VERSION`**; today a v1 worker would be rejected by a v2 host, which defeats dual-stack.
2. If the value is `>= 2` **and** `hot_reload_dispatch_v2` is present, the generation uses v2. Otherwise v1.
3. The host keeps both code paths. A v1 worker is fully supported; the bench reports both rows.
4. `PROTOCOL_VERSION` in `protocol.rs` becomes the maximum the crate speaks; the *worker* may speak less. Do not reject a v1 worker because the host is newer.
5. The C conformance test builds a fixture that speaks protocol 1 and one that speaks protocol 2; both must load and answer. The ABI fingerprint does not change.

## B.6 Acceptance for H4

| Check | Pass condition |
|---|---|
| Boundary bench, v2 GET | encode + decode < 1 µs total; worker copies the response body once, host slices it without a copy |
| Boundary bench, 4 KiB + 18 KiB trip | < 4 µs, wire < 24,000 B |
| Copy-count test | a counting allocator sees exactly 1 request-body copy and 1 response-body copy |
| Ownership test | drop the response future before reading; frame is freed exactly once; generation unloads |
| Reload under load | swap while 32 responses are in flight; no crash, old generation unloads after the last body |
| v1 compatibility | old fixture still answers through the v1 path |
| Fuzz | random truncated/oversized frames return a status, never panic or read out of bounds |

**Expected effect:** 31.2 µs → under 4 µs for the timed trip; 4 KiB body traffic loses 33 % base64 inflation; two body copies disappear. The existing bench gains v2 rows; the claim stands only when those rows run.

**Risk:** ownership. The three rules that keep it safe: (a) a frame never outlives its `Arc<Generation>`; (b) the worker never frees a frame the host may still read; (c) no frame crosses a reload without an `Arc`. Write the drop-order test before the happy path.

---

## B.7 H5: async completion ABI with a bounded in-flight window

**Problem, stated correctly:** the host's `spawn_blocking` per request is not the guest runtime serializing (that claim is false, §9). It is a thread-pool hop and a parked thread per in-flight request. At 1,000 concurrent connections that is 1,000 blocking tasks; tokio's blocking pool is bounded (512 by default), so excess requests queue. The boundary is synchronous by design, so the host has no way to apply backpressure except the blocking pool.

**What H5 buys:** the host awaits a completion instead of parking a thread; the worker owns the queue depth; the host can reject with 503 when the generation is saturated. It does **not** make the handler parallel — the handler already runs on whichever thread calls `block_on`. It removes a thread hop and gives an explicit bound.

### B.7.1 ABI

```c
/* Called from a worker thread after the frame is ready. The host owns the frame. */
typedef void (*hot_reload_complete_fn)(void* user, hot_reload_buffer_t response);

/* 0 = accepted; 1 = queue full (host should retry or 503); 2 = bad request. */
int32_t hot_reload_submit(const uint8_t* head, size_t head_len,
                          const uint8_t* body, size_t body_len,
                          hot_reload_complete_fn on_complete, void* user);
```

Rules:

* `on_complete` is called **exactly once** for every accepted submit, on a worker thread, and never after `hot_reload_drain` returns 0.
* The worker copies the request before returning from `submit`; the host may drop its head/body buffers immediately.
* On success, `response.status` is 0 and `response.ptr` is non-null; on failure, `status` is non-zero and `ptr` is null. The host owns the buffer and releases it with `hot_reload_free`. `Buffer` is a raw-pointer value and is not `Send`; the callback wraps it in the response owner (which holds the generation `Arc`) and sends that owner, not the bare `Buffer`.
* The callback must not block. It moves the frame into a oneshot sender and wakes the host task; that is all.
* The worker keeps a bounded queue (`capacity`, default 256). `submit` returns 1 immediately when full; it never blocks.
* `int32_t hot_reload_drain(uint64_t timeout_ms)` stops accepting, waits for in-flight completions up to the timeout, and returns 0 when drained or 1 on timeout. The loader calls it before unload.

### B.7.2 Host side

```rust
let (tx, rx) = tokio::sync::oneshot::channel();
let slot = CompletionSlot::new(tx);          // Arc, leaked into user pointer
match gen.submit(head, body, slot.clone()) {
    Submit::Accepted => {}
    Submit::Full => return Ok(status_503()),
    Submit::Bad => return Ok(status_400()),
}
let frame = rx.await.map_err(|_| status_500())?; // Buffer, no blocking thread
```

`CompletionSlot` holds the `Arc<Generation>` and the sender. The C callback reconstructs the `Arc` from the user pointer, sends the frame, and drops its reference. If the host task is cancelled, the receiver is gone; the callback drops the frame and frees it. A slot is never freed before the callback, so `user` stays valid even on cancellation.

### B.7.3 Guest side

A fixed pool per generation, not a task per request:

```rust
// Created once by `hot_reload_warm`; N threads for the life of the generation.
for _ in 0..pool_size {
    std::thread::spawn(move || loop {
        let job = rx.recv()?;                 // bounded channel, capacity 256
        let frame = catch_unwind(|| encode_frame(dispatch_blocking(job.req)));
        (job.complete)(job.user, frame);       // exactly once
    });
}
```

* The handler stays synchronous. Axum's bridge still runs its internal current-thread runtime on the pool thread; it does not need a second pool.
* `pool_size` defaults to 2 and is capped at 4, so a generation cannot spawn unbounded threads. Expose it as `HotReloadBuilder::worker_threads(n)`; the queue bound is the backpressure: `submit` returns `Full` instead of growing.
* No `spawn_blocking` and no per-request `spawn`: the cost H5 removes is the tokio blocking-pool hop and the per-request task, not the handler thread.
* The pool and its channel exist from `warm` (E5) and are stopped by `drain` + `shutdown`. `drain` closes the channel, joins the threads with the timeout, and reports a timeout instead of freeing a generation that still has a running handler.

### B.7.4 Reload interaction

1. Host stops submitting to the old generation at swap time (new requests go to the new `Arc`).
2. `drain(100)` on the old generation. If it returns 0, call `shutdown`, then unload.
3. If it returns 1 (a handler is stuck), **do not unload**. Move the old generation to a `retired` list, keep the `Arc`, and retry the drain on the next reload. This trades a bounded leak for a use-after-free.
4. `hot_reload_drain` must not be called from inside a handler (deadlock); document it as loader-only.

### B.7.5 Acceptance for H5

| Check | Pass condition |
|---|---|
| Seam load bench, 64 concurrent GETs | p99 no worse than today; throughput measured, not assumed |
| In-flight bound | submit returns `Full` at capacity; host returns 503; no unbounded queue |
| Cancellation | 1,000 cancelled requests; zero frames leaked (allocator counter) |
| Reload under load | swap with 64 in flight; no crash; old generation retires after drain |
| Stuck handler | drain timeout keeps the old generation alive; second reload still works |

**Expected effect:** removes one parked thread and one thread-pool hop per request. Measure it; do not promise 2×. The larger, certain win is bounded memory and predictable tail latency under concurrency.

**Risk:** callback life cycle and unload ordering. The slot refcount and drain rule above are the whole design; implement the drop tests first.

---

# Part C — Hard programme (Wave C)

These are the items that need design work but move the big terms: scan breadth, link time, image size, cold state, and cargo's floor. Each is specified with its fallback, because every one of them can fail on an unusual workspace.

## H1. Dep-info-exact watch set

**Where:** `watch.rs` (the path set), `builder.rs` (where the artifact path is known), `cli/src/main.rs`.

**Problem E1 does not solve:** a stat per file is cheap, but the *set* is still "everything under `src/` plus `Cargo.toml`". A worker with a 200 MB `src/assets` directory, generated fixtures, or a vendored crate pays a stat — and, on first scan, a hash — for files rustc never reads. Conversely, `include_str!("../../templates/page.html")`, `include_bytes!` and generated files outside `src/` are **not watched at all** today: editing them does not reload the worker.

**Source of truth:** rustc writes a dep-info file next to every artifact: `target/debug/deps/<crate>-<hash>.d`. Format:

```
C:\work\app\target\debug\deps\app-1a2b.d: C:\work\app\src\main.rs \
 C:\work\app\templates\page.html C:\work\app\src\routes\posts.rs
```

Spaces are escaped with `\ `; the first token before `:` is the output. Cargo also writes dep-info for build scripts and their `rerun-if-changed` inputs under `target/debug/build/<pkg>-<hash>/`.

**Change:** after every successful build, resolve the worker's `.d` file (newest whose stem starts with the crate name; the exact path is also printed in cargo's `compiler-artifact` message as `filenames`, but not the `.d`; prefer scanning `target/<profile>/deps` for `<crate>-*.d`). Parse it into a path set. The watch set becomes:

```
watch_set = directory_listing(src/)          // catches add/remove, cheap stats
          ∪ parsed_dep_info                   // catches include_str!, build-script inputs, generated files
          ∪ { Cargo.toml, Cargo.lock, build.rs, .cargo/config.toml }
```

Rules:

* **Directory listing is still needed.** A `.d` file cannot tell you about a file that was just created or deleted until the next build. Listing `src/` keeps add/remove detection; content hashing is limited to the union.
* **Content edits to unused files under `src/` stop triggering a rebuild.** That is correct: they are not build inputs. Document it in `HOT_RELOAD.md`; users who want a reload on every save under `src/` can pass `--watch src` to force the old behaviour.
* A missing `.d` (first run, build failure, clean) falls back to the current manifest + `src/` scan. Never fail the reload because dep-info is absent.
* Build scripts: cargo writes their dep-info under `target/<profile>/build/<pkg>/<hash>/out/*.d` (not `build/<pkg>-<hash>/`). Parse every such file once per build, plus the `output` files that carry `cargo:rerun-if-changed`. Bound the count (e.g. 10k files) and warn beyond it.
* Paths are canonicalised once; on Windows, compare case-insensitively.
* A `.d` entry that no longer exists is kept in the set until the next build, so a deletion triggers a build (and the build fails normally if the file is required).

**Gain:** the scan set becomes exactly the build graph. On the default `src/` scope, the win is mostly correctness (`include_str!` now works). On a large app with assets or vendored data inside `src/`, it removes the dominant scan term. The 10k-file bench should show the set size drop; report both set size and scan time.

**Risk:** dep-info parsing is platform-specific (spaces, backslashes, non-UTF-8 paths). Parse bytes, not `String`; treat unparsable lines as a fallback trigger, not as an error. Keep the polling watcher working with a partial set.

**Proof:** fixtures: `include_str!` outside `src/` (edit → reload), unused 10 MB asset under `src/` (edit → no build, and a test asserting the artifact hash is unchanged), deleted source file (→ rebuild attempt). Bench: watch set size and scan p50 on the 10k-file tree, E1-only vs H1.

## H2. Thin worker: link the app once, relink only the routes

**Where:** `builder.rs`, `loader.rs` (staging and search paths), `hotreload-cli`, example workspace layout, `HOT_RELOAD.md`.

**Problem:** every rebuild statically links the whole dependency graph (axum, tokio, iron, sqlx, …) into one `cdylib`. Link time dominates incremental builds, and the artifact is huge, which then makes E3's copy and `dlopen` expensive.

**Design — two tiers, both opt-in:**

**Tier 1, cheap: shared `std`.** Pass `-C prefer-dynamic` to the worker build. The worker links `libstd` dynamically instead of embedding it. This shaves a fixed slice from every link and artifact, needs no workspace change, and is supported on all tier-1 platforms. The dylib must be findable at load: on Linux set `-Crpath=$ORIGIN` or `LD_LIBRARY_PATH`; on Windows copy `std-*.dll` next to the staged worker or call `AddDllDirectory`; on macOS use `@rpath`.

**Tier 2, the real win: a support dylib.** The application splits into:

```
app-support   crate-type = ["dylib"]   // axum, tokio, iron, db, templates; changes rarely
app-routes    crate-type = ["cdylib"]  // handlers + router only; changes every save
```

`app-routes` links `app-support` dynamically. A save that touches only `app-routes` recompiles one small crate and links one small `cdylib`; the support dylib is untouched. A change to a support crate falls back to the full link.

Search path at load: stage the support dylib beside the worker and load it first with `Library::new` (so the worker's `DT_NEEDED` resolves to the already-loaded copy), or set the platform search path for the process before `dlopen`. Do not rely on the current directory.

**Same-toolchain rule:** a `dylib` embeds rustc metadata and links `libstd`; host, support and worker must be built by the same rustc with the same flags. Record the toolchain hash from `rustc -vV` and rebuild support when it changes. This is a dev tool; a mismatch is a loud build error, not a silent load.

**What does not work:** registry dependencies cannot be switched to `dylib` without vendoring and patching their manifests. So a stock `cargo add axum` app still statically links axum into the support dylib, but it is linked **once**, not on every route edit — which is the point.

**Gain:** the reload link becomes the size of the route crate, not the graph. Expect 2–10× faster link and a 5–50× smaller reloaded artifact on a medium app; measure both. Tier 1 alone gives a smaller, fixed win with a one-line flag.

**Risk:** High. Dynamic linking across a reload is exactly where use-after-free and symbol interposition bite. Rules: never pass a Rust type across the support boundary except through `app-support`'s own public API; do not unload support while any worker is alive; stage support once per toolchain, not once per generation; keep a `--static` fallback (today's behaviour) as the default until the example passes the full suite.

**Proof:** example app with axum + iron + sqlx; reload bench phases `build` and `link`, static vs tier 1 vs tier 2; artifact bytes; 20 reloads with a request between each; `ldd`/`dumpbin` listing.

## H3. Split debug info, strip the load image, export only the ABI

**Where:** `builder.rs` flags, `loader.rs` staging, `HOT_RELOAD.md` debugging section.

**Problem:** a debug `cdylib` carries DWARF (Linux) or a PDB (Windows) that the loader maps or reads; the file can be 100–500 MB. `dlopen` maps it, relocates it, and the first request page-faults through it. Only the code and data are needed at runtime; debug info is needed by a debugger, offline.

**Change:**

* Linux: `-Csplit-debuginfo=unpacked` and `-Cstrip=debuginfo` for the loaded artifact; keep the `.dwp` beside it. macOS: `packed`/dSYM and `strip -S` on the loaded copy. Point the docs at `debugedit`/`gdb`/`dsymutil`.
* Windows MSVC: PDBs are already separate; ensure `/DEBUG:FASTLINK` (E8) and do not embed. Windows GNU: `-Csplit-debuginfo=packed` where supported; otherwise strip a copy and keep the original for symbols.
* Export list: pass a linker version script (ELF) or `.def` (Windows) that exports only `hot_reload_*` and the allocation functions. This shrinks the dynamic symbol table and removes relocation work for symbols nobody imports. `#[no_mangle] pub extern "C"` symbols stay exported.
* Do not strip the symbol table needed by `backtrace`; keep `.symtab` locally, ship the sidecar.

**Gain:** staging and `dlopen` operate on a fraction of the bytes; expect 2–5× smaller image for debug builds, proportional wall-time win on stage/load. Measure with a 100 MB fixture.

**Risk:** a panic backtrace without the sidecar is less useful; print the sidecar path in the panic hook. Stripping the wrong artifact makes debugging impossible; never strip in place when `--library` is set.

**Proof:** load bench: stage, `dlopen`, first request, RSS; file sizes; a backtrace test that resolves through the sidecar.

## H4. Protocol v2

See Part B, §B.1–B.6. This is a cross-reference, not a duplicate.

## H5. Async completion ABI

See Part B, §B.7. Cross-reference.

## H6. Route manifest and host fast paths

**Where:** `hotreload/src/guest.rs` (new export), `hotreload-axum/src/host.rs` (router construction), `hotreload/src/lib.rs` (manifest types).

**Problem:** every request, including `GET /favicon.ico` that the app does not define, crosses the boundary, allocates a generation-pinned frame, and runs the guest router to produce a 404. `HEAD` and `OPTIONS` are also dispatched even when the answer is mechanical.

**Design:** after `warm`, the guest exports a manifest of its route table:

```c
/* Worker-owned buffer; host copies then calls hot_reload_free. Status 0 = present. */
hot_reload_buffer_t hot_reload_manifest(void);
```

```rust
pub struct RouteManifest {
    pub routes: Vec<RouteEntry>, // method, path pattern, kind, has_body
}
pub enum RouteKind { Handler, StaticDir { mount: String }, NotFound }
```

**Iron integration:** the pieces exist. `iron::Application::routes(&mut self) -> &mut Router`, `Router::table() -> RouteTable`, and `RouteTable::routes() -> &[Route]` are public. The axum worker bridge keeps the built `Application` and takes `app.routes().table()` once, then serialises each `Route` into `RouteEntry`. The sync `export_handler!` has no router, so its manifest is empty and the host dispatches everything. If a `Route` field is private, add a public accessor rather than a second route model.

The host builds a small router in front of the fallback:

* A path with no matching pattern and no static mount → host `404` without dispatch. A path that matches but with a different method → host `405` with `Allow`, without dispatch.
* `HEAD` for a `GET` route → dispatch `GET`? No: dispatch the route once and drop the body would still run the handler. Only mechanical routes (static files, health) get host HEAD; otherwise dispatch and let the guest answer.
* Static mounts the app declares as host-servable (`static_dir("/assets", "public")`) can be served by the host with `ServeDir` when the flag is on. Range requests, MIME and caching then follow the host's implementation; document the difference and keep it opt-in.

Manifest refresh: at every swap, fetch the new manifest before publishing. If the fetch fails, publish with an empty manifest and fall back to dispatching everything (never 404 a real route).

**Gain:** 404s, favicon probes, asset requests and `OPTIONS` preflights avoid the ~32 µs trip. For a page with 30 assets, the browser-visible win is large even though each asset is small. Measure per route class.

**Risk:** a stale manifest can 404 a route that exists. The empty-manifest fallback and the "manifest must come from the generation being published" rule close it. Do not route on the manifest for methods with bodies unless the pattern is exact.

**Proof:** route bench: `/assets/app.css`, `/nope`, `OPTIONS /posts`, `HEAD /`; compare dispatched vs host. Manifest round-trip test after two reloads.

## H7. State snapshot and host-owned services

**Where:** `hotreload/src/guest.rs`, `loader.rs`, `hotreload-axum/src/host.rs`, example app.

**Problem:** a swap builds a new generation with fresh state: template caches, in-memory maps, session store, DB pool. The first request after a swap pays reconnection and cache warm; data that should survive a code edit (a dev session, a seeded fixture) disappears.

**What cannot be done generically:** sharing an arbitrary Rust `AppState` across two `cdylib`s. Rust types, vtables and `TypeId` are not stable across independently compiled images; passing a `dyn Any` through the C ABI is undefined behaviour. Do not attempt it.

**What can be done — two opt-in hooks.** The worker export macro grows an optional form:

```rust
hotreload_axum::export!(app, snapshot = || snapshot_bytes(), restore = |bytes| restore_bytes(bytes));
```

Without the arguments the bridge exports neither symbol, and the host starts fresh as it does today. With them, the bridge owns the two functions and the host calls them at the points below.

**The hooks:**

```c
/* Worker allocates; host copies then calls hot_reload_free. Status 0 = present. */
hot_reload_buffer_t hot_reload_snapshot(void);   /* app-defined bytes, version tag inside */
/* 0 = restored, 1 = ignore and start fresh. */
int32_t hot_reload_restore(const uint8_t* data, size_t len);
```

* Order is fixed: take a snapshot from the **old** generation before the swap, load the new library, call `restore`, call `warm`, then publish. A function in an unloaded library cannot be called, so `restore` runs only after the new library is open. A non-zero result means fresh state.
* Snapshot is capped at 1 MiB. A larger snapshot is dropped with a warning. A failed or slow snapshot (over 50 ms) must not block the swap.
* The app decides what to serialise: seeded data, feature flags, a dev session map. It must **not** serialise pools, file handles, threads or `Arc`s.
* Snapshot is best-effort and dev-only. A schema change across an edit is normal; the version tag makes it a fresh start, not a crash.

**Host-owned services:** long-lived resources (DB pool, HTTP client, cache) belong to the host process. The app can receive them at init through its own mechanism (for example a global installed by the host before load, or a connection URL in an env var). A generic C service table is possible for byte-oriented operations (`get`, `set`, `publish`), but it cannot carry a `sqlx::Pool`. State that plainly in the docs; do not promise generic pool sharing.

**Gain:** first request after swap avoids reconnection and cache warm; in-memory dev data survives. Target: first-request p50 < 10 ms on the example app. Measure with and without a snapshot.

**Risk:** a snapshot that pretends to be portable across code versions will break. Version it, validate it, start fresh on any doubt. Never block the swap on a slow snapshot (budget 50 ms).

**Proof:** example app with a seeded 10k-row in-memory map and a session; reload; count DB connects and time to first response; corrupt-snapshot test falls back to fresh.

## H8. rustc fast path with cargo as the oracle

**Where:** `builder.rs`, new `cargo_oracle.rs`, CLI flag `--fast-rebuild` (experimental).

**Problem:** every save spawns `cargo build`. Even with a warm cache and no changes, cargo pays process start, manifest parsing, workspace resolution, fingerprint checks and jobserver setup: roughly 100–300 ms before rustc does anything. For a one-file edit in one crate, that floor can be larger than codegen + link.

**Design:** cargo remains the only supported build. The fast path is an optimisation that cargo validates.

1. On the first successful build, run cargo with `--verbose` (or capture the child process) and record the **exact rustc argv and env** for the worker crate: `--crate-name`, `--edition`, `--crate-type cdylib`, every `--extern`, `OUT_DIR`, `CARGO_PKG_*`, `CARGO_ENCODED_RUSTFLAGS`, `--cfg`, features, `-L` paths, `--emit`, `-C` flags.
2. On the next save, compare the changed set with the oracle:
   * If only files belonging to the worker crate's own dep-info changed (no `Cargo.toml`, `Cargo.lock`, `build.rs`, dependency source, toolchain or feature change), re-run the recorded rustc argv directly. Rustc incremental compiles the crate; the artifact is written to the same path.
   * Otherwise, run cargo normally and re-capture the oracle.
3. After a direct rustc run, verify: exit status 0, artifact exists and is newer, and the artifact loads. If any check fails, run the full cargo build once and report the cargo diagnostic (never leave the developer with a half-built worker).
4. Invalidate the oracle on: `Cargo.toml`/`Cargo.lock`/`.cargo/config.toml` change, `rustc -vV` change, profile change, feature change, `target/` clean, build-script rerun, or any cargo error.

**Why it is safe enough for dev:** the oracle is only used when the build graph is untouched; the artifact still comes from the same rustc with the same flags; the fallback is one cargo run away. A wrong fast path shows up as a failed load or a stale route, not as silent corruption, because the artifact is validated by `warm`.

**Gain:** removes cargo's floor from the common edit. Target: reload bench `build` phase, 10 single-file edits in one crate, cargo vs fast path. If the measured floor is 150 ms and link is 300 ms, this is a 30 % reload win; on a workspace where cargo's floor is 500 ms, it is the largest single win available.

**Risk:** High. Rustc argv is an implementation detail; a missed env var produces a subtly different build. Feature-gate it, default off until the example app survives a week of use, and always keep the cargo path exercised in CI.

## H9. Reload pipeline: stream, load off-thread, prefetch

**Where:** `builder.rs:97-149`, `loader.rs:186-250`, `cli/src/main.rs`.

Three smaller pipeline changes that stack with the rest:

1. **Stream cargo JSON.** `CargoBuilder::build` uses `Command::output`, which reads `stdout` to EOF before it returns. Parse `compiler-artifact` events as they arrive; the worker artifact path and fresh flag arrive before the process exits. Start staging the artifact as soon as it is complete, and keep reading the rest for diagnostics. Requires the build to keep stdout open; do not `wait()` before reading.
2. **Load while the old generation serves.** Already true inside the reloader (load happens outside the lock). Make the CLI overlap post-build work: compute the artifact hash (E4) and the new fingerprint while `dlopen` runs, not before it.
3. **Prefetch the image.** After a successful load, call `posix_fadvise(WILLNEED)` on the staged file (Linux) or touch the first N pages by reading them; warm already touches most. Measure before keeping it.

**Gain:** hides 10–50 ms of staging/load behind work the loop already does; no semantic change. Do not claim a number until the reload bench splits the phases.

**Risk:** low. The streaming change is the only one that touches process management; keep a timeout and kill the child on drop.

## H10. What is deliberately not proposed

These look attractive on paper and are rejected with reasons in §9: multi-thread guest runtime as a throughput fix, `RwLock`/`ArcSwap` as a headline win, mmap-based artifact loading, in-process `rustc` as a library, and a JSON-free protocol without a version bump.

---

# Part D — Proof, rollout, and corrections

## 6. Benchmarks that must exist before any gain is claimed

The repository already has `crates/hotreload/benches/boundary.rs` (delivered with this spec as a patch) and `crates/iron/benches/{request,load}.rs`. The reload loop itself has no bench. Add three harnesses, all `harness = false` and dependency-free, in the style of `boundary.rs`:

### 6.1 `crates/hotreload/benches/reload.rs`

Measures one save → served cycle on a sample worker. Flags: `--smoke` (one cycle), `--samples N` (default 7), `--no-build` (reuse an artifact), `--phase detect|build|stage|load|warm|first|all`.

Procedure per sample:

1. Append a comment to one route file (`examples/hot-reload/guest/src/lib.rs`).
2. `wait_settled(16 ms, 50 ms)`; record detect time.
3. `builder.build()`; record build time and `cargo` wall time.
4. Hash the artifact (E4); record whether it changed.
5. Stage and load; record stage and `dlopen` separately.
6. `hot_reload_warm`; record warm time.
7. Issue one HTTP request through the seam; record first-request time.
8. Print a row and the p50/p90 across samples. Remove the appended comments between samples so the file does not grow.

Report: `detect`, `cargo`, `build`, `link` (from cargo JSON timings if available), `stage`, `load`, `warm`, `first`, `artifact bytes`, `swapped yes/no`.

### 6.2 `crates/hotreload/benches/watch_scan.rs`

Builds a temp tree of 1k and 10k files (1 KiB and 10 KiB variants), then times 20 scans. Prints `files`, `bytes`, `p50`, `p99`, `set size`. Runs the old and new watcher implementations behind a feature or a copy of the old loop for comparison. This is the only acceptable proof for E1, E16, E17 and H1.

### 6.3 `crates/hotreload-axum/benches/seam.rs` (or `examples/seam_load.rs`)

A std-only TCP load generator: N keep-alive connections, M requests, reports req/s and p50/p99. Runs four configurations against the same worker:

* plain axum router, no seam (baseline);
* seam v1, current code;
* seam v2 (H4);
* seam v2 + async (H5).

Also a 1 MiB POST round trip and a 50-concurrent GET phase. Without this, no statement about "requests through hot reload" is allowed.

### 6.4 Small ones

* `stage.rs`: 1 MB and 100 MB file, `fs::copy` vs `hard_link`, 10 rounds.
* `reload_memory.rs`: 20 reloads, record process RSS and temp-dir bytes after each; assert the temp dir does not grow without bound and threads do not accumulate.
* `isolation.rs`: run the reload bench with the worker serving a request every 10 ms; assert zero dropped connections across 20 swaps.

### 6.5 Interpreting results

* Same machine, same power profile, same worker, same feature set. Report the commit hash and `rustc -vV`.
* p50 and p99; a single run is an anecdote.
* Report failures, not only medians. A faster median with one failed load is a regression.
* Every table cell gets a unit and a source: measured, target, or not measured.

---

## 7. Rollout

One item per PR. A PR includes its bench output and the existing tests pass unchanged (except the protocol PR, which adds a v2 fixture).

| Wave | PRs | Gate |
|---|---|---|
| 0 | `boundary.rs` bench patch; baseline numbers in this doc | bench runs on Linux and Windows; numbers recorded |
| 1a | E1, E3, E4, E12, E13 | scan < 5 ms at 1k files; stage < 1 ms at 100 MB; load bench logging gap < 5 %; no session regressions |
| 1b | E2, E5, E6, E7, E9, E10, E11, E14, E15 | one build per burst; first request after swap < 10 ms; no leaked runtime over 20 reloads |
| 1c | E16, E17, E18 (optional) | event backend detects < 100 ms; FNV fallback tests pass |
| 2a | H4 | v2 bench < 4 µs; copy count = 2; v1 fixture passes; fuzz clean |
| 2b | H5 | seam bench at 64 concurrency; bounded queue; cancellation test; drain/retire test |
| 3a | E8, H3 | build/link and stage/load split before/after; backtrace resolves |
| 3b | H1 | `include_str!` fixture reloads; unused asset does not; scan set size reported |
| 3c | H8 | 10 single-file edits, cargo vs direct rustc; fallback on every invalidation case |
| 3d | H2 | example app link time and artifact size; same-toolchain guard; static fallback |
| 4 | H6, H7, H9 | route bench per class; snapshot/restore and corrupt-snapshot test; reload bench pipeline split |

Stop conditions:

* Any benchmark shows a regression larger than noise → revert that PR, keep the rest.
* A hard item needs more than one week without a measured win → move it to "parked" with the measurement that stopped it. A negative result is a valid deliverable.
* The default build must keep working after every PR: `cargo test -p hotreload`, `cargo test -p hotreload-axum`, examples build. Optional features are additive.

---

## 8. Definition of done for the whole programme

A release can claim "much faster hot reload" only when all of these are true:

- [ ] Boundary trip for 4 KiB + 18 KiB is **measured** < 4 µs, with v1 and v2 rows in the same run.
- [ ] Wire size for that trip is **measured** < 24,000 B.
- [ ] Save → swap on the sample worker is **measured** with every phase split, before and after, on one machine.
- [ ] Staging a 100 MB artifact is **measured** < 1 ms (hard link) with content unchanged.
- [ ] Detection is **measured** p99 < 100 ms, and idle CPU is recorded.
- [ ] Console throughput through the seam is **measured** against plain axum at 8 and 64 connections.
- [ ] Logging costs < 5 % throughput, measured by the existing load bench.
- [ ] 20 reloads under load: zero dropped requests, RSS and temp-dir growth recorded and bounded.
- [ ] v1 C fixture and v1 Rust fixture both pass against the new host.
- [ ] A failed build, a failed load and a panicking handler each leave the old generation serving.
- [ ] The docs state the same numbers, with the command that produced them.

Anything not checked above is either "not measured" in the release notes or absent from the claim.

---

## 9. Corrections to the second review, and rejected ideas

These were checked against the tree and, where possible, by measurement. They matter because a spec built on a false premise spends effort in the wrong place.

### 9.1 "The guest's current-thread runtime serializes all requests" — false

`hotreload-axum/src/guest.rs:44` builds `new_current_thread()`, but tokio's `block_on` runs the future on the **calling** thread. Four OS threads calling `block_on` on one shared current-thread runtime run their futures at the same time. Probe: four 50 ms timers → **52.2 ms**, not 200 ms. A 20 ms variant took 30.9 ms because Windows timer granularity is ~15.6 ms, not because of serialization.

Consequence: do **not** switch to a multi-thread guest runtime as an "easy N× win". The real per-request cost is the host `spawn_blocking` hop and the envelope. If concurrency needs a bound, that is H5, not `worker_threads(N)`.

### 9.2 "The watcher re-reads the whole tree every 250 ms" — true only for the watched set, which is not the whole tree by default

The CLI watches the worker manifest and its `src/` directory. A custom `--watch` can widen it to a repository. E1's win is real but scales with the watched set; report the set size with the scan time. H1 makes the set exact instead of guessing.

### 9.3 "The reloader holds the lock while loading" — false

`Reloader::reload_from` builds and loads the new generation **before** locking `state`; only the pointer swap is under the mutex. Requests continue on the old generation during `dlopen`. Keep this property; do not "fix" it.

### 9.4 "About 8 body copies" — closer to 6, and two of them are the cheap ones

Measured path per direction: `to_vec` (1), base64 encode (2), write into the envelope (3), base64 decode (4), decode into an owned `String`/`Vec` (5), `Body::from` (6). E6 removes two; H4 removes the rest. The ~32 µs is dominated by base64 and JSON, not the 94 ns memcpy of 18 KiB.

### 9.5 "Hard-link staging is risk-free" — false for `--library` mode

An external builder can rewrite the artifact in place. A hard link would then mutate the bytes of a loaded image. E3 splits cargo mode (link allowed) from `--library` (copy only) and keeps a content check. That is the whole reason E3 is not a one-line patch.

### 9.6 "A multi-thread guest runtime is the biggest per-request win" — rejected as stated

See 9.1. A bounded worker pool belongs to H5, where it is paired with a completion ABI and backpressure. Adding threads without that only moves the queue.

### 9.7 "Bind before build is a performance win" — only time-to-first-byte

Total reload time is unchanged. E9 is a UX fix, keep it, but do not count it in a speed table.

### 9.8 Sharing live app state through a C vtable or `dyn Any` — rejected

Rust vtables, `TypeId` and layout are not stable across independently compiled `cdylib`s. Passing a `dyn Any` or a host trait object into the worker is undefined behaviour, not a feature. H7 offers serialised snapshots and host-owned infrastructure instead.

### 9.9 Manual `mmap` of the artifact as a load shortcut — rejected

`dlopen` already maps the image and performs relocations. Loading bytes yourself does not avoid the loader; it duplicates it.

### 9.10 In-process `rustc` as a library — rejected

No stable library interface, huge dependency surface, and it would not remove the linker. H8's direct-`rustc` subprocess is the supported approximation.

### 9.11 `RwLock` / `ArcSwap` as a headline optimisation — parked

The request path clones an `Arc` under an uncontended mutex: tens of nanoseconds. The load bench does not even include it. Profile at 1,000 connections after H5; only then replace it. E18 is deliberately last.

### 9.12 Event watching without stat-gated scanning — rejected

Events alone still require a content scan to answer "did anything actually change", and they miss events on network drives. E16 requires E1. Keep the 2 s safety poll.

### 9.13 "SIMD hashing makes scanning 50× cheaper" — only per hashed byte

Without E1 the watcher still reads every byte. SIMD makes the read cheaper but not free; stat gating is what removes the read. Land E1 first, then measure whether E17 is still visible.

### 9.14 "Lower opt-level to 0 for faster builds" — not proposed

The workspace already uses dev `opt-level = 1`, deps `2`. Changing it trades handler speed for build speed and is the application's choice, not the reloader's.

---

## 10. C header additions

The existing header is `crates/hotreload/include/hotreload.h`; it defines `hot_reload_buffer_t` as `{ ptr, len, cap, status }`, `HOT_RELOAD_ABI` (the unchanged fingerprint) and `HOT_RELOAD_PROTOCOL 1u`. **Do not redefine the buffer type or the ABI fingerprint.** Bump only the protocol macro and add the prototypes:

```c
/* The wire version this worker speaks. Bump together with protocol::PROTOCOL_VERSION. */
#define HOT_RELOAD_PROTOCOL 2u

/* v2 transport: head and body are separate host-owned inputs. */
HOT_RELOAD_EXPORT hot_reload_buffer_t
hot_reload_dispatch_v2(const uint8_t* head, size_t head_len,
                       const uint8_t* body, size_t body_len);

/* Optional life-cycle hooks. */
HOT_RELOAD_EXPORT int32_t hot_reload_warm(void);
HOT_RELOAD_EXPORT void    hot_reload_shutdown(void);

/* Optional async completion (H5). */
typedef void (*hot_reload_complete_fn)(void* user, hot_reload_buffer_t response);
HOT_RELOAD_EXPORT int32_t hot_reload_submit(const uint8_t* head, size_t head_len,
                                            const uint8_t* body, size_t body_len,
                                            hot_reload_complete_fn on_complete,
                                            void* user);
HOT_RELOAD_EXPORT int32_t hot_reload_drain(uint64_t timeout_ms);

/* Optional dev state snapshot (H7). */
HOT_RELOAD_EXPORT hot_reload_buffer_t hot_reload_snapshot(void);
HOT_RELOAD_EXPORT int32_t hot_reload_restore(const uint8_t* data, size_t len);

/* Optional route manifest (H6). */

#define HOT_RELOAD_STATUS_TOO_LARGE 4
HOT_RELOAD_EXPORT hot_reload_buffer_t hot_reload_manifest(void);
```

Status codes stay compatible: 0 ok, 1 bad request/head, 2 panic, 3 bad response, 4 body too large. The host frees every buffer with `hot_reload_free`, including snapshot and completion buffers. No new allocator and no new free function.

A C worker that implements only v1 remains loadable. A host that speaks v2 must probe `hot_reload_protocol` before calling any v2 symbol.

---

## 11. Deliverables and reproduction

In this workspace:

* `iron-hotreload-performance-proposals.md` — this specification.
* `iron-boundary-bench.patch` — 241 lines: `crates/hotreload/benches/boundary.rs` plus the `[[bench]]` entry in `crates/hotreload/Cargo.toml`. It applies cleanly to the analysed commit.

Apply and run the baseline:

```sh
git apply /path/to/iron-boundary-bench.patch
cargo bench -p hotreload-cabi --bench boundary          # full run
cargo bench -p hotreload-cabi --bench boundary -- --smoke # quick check
cargo bench -p iron --bench request --bench load
```

`--smoke` is one round with fewer samples; do not quote its numbers. The full run takes about a minute and prints a markdown table with wire sizes. If the bench is run without the patch, `crates/hotreload` has no `boundary` target and the command fails; that is expected.

No iron source file was modified. The bench lives only in the patch; the clone in `/tmp/iron-analysis` is disposable.

---

## Appendix A. Measured baseline, raw rows

Boundary (real crate, `bench` profile, 5 rounds, median; latest idle run):

```
request  encode  3,277.6 ns   wire 5,934 B
request  decode  3,638.1 ns
response encode 18,944.8 ns   wire 24,852 B
response decode 12,169.3 ns
trip            31.2 µs       wire 30,786 B
GET      encode    291.6 ns   wire   308 B
GET      decode    960.5 ns
tiny res encode    137.5 ns   wire   120 B
tiny res decode    385.1 ns
18 KiB memcpy      93.7 ns
```

Other idle run, same bench and machine: 3,408.5 / 3,986.4 / 16,000.9 / 11,430.5 ns, 33.5 µs trip. Busy run: 4,533.2 / 5,131.8 / 20,480.9 / 14,848.6 ns, 45.0 µs if summed. Use one run at a time.

Load (40,000 requests, 8 connections, 8 threads):

```
verbose   98,529 req/s  p50 66.9 µs  p99 267.0 µs  CPU 2.125 s
 ters      94,626 req/s  p50 68.4 µs  p99 304.2 µs  CPU 1.875 s
off      114,765 req/s  p50 60.0 µs  p99 187.6 µs  CPU 1.562 s
```

Request edge highlights:

```
sqlite find one row        1,128.0 ns
dispatch GET / (prebuilt)  4,183.4 ns
dispatch GET / (signed in) 5,415.9 ns
axum plain GET /           2,177.4 ns
normalize path                44.7 ns
session mint + commit        542.6 ns
view render_source         5,089 ns
```

Caveats: one Windows laptop, one run per load phase, `bench` profile. Ratios are the claim; absolute times will differ on other machines. The earlier copied harness produced the same wire sizes within 0.4 % (5,928/24,759 B, 3 response headers), which is the only thing it is used for; its timing rows are not compared across processes.

## Appendix B. Per-item file map

| Item | Primary files |
|---|---|
| E1 | `crates/hotreload/src/watch.rs` |
| E2 | `watch.rs`, `crates/hotreload-cli/src/main.rs` |
| E3, E4 | `crates/hotreload/src/loader.rs`, `reloader.rs` |
| E5 | `crates/hotreload/src/guest.rs`, `loader.rs`, `crates/hotreload-axum/src/guest.rs` |
| E6 | `crates/hotreload-axum/src/host.rs`, `guest.rs`, `protocol.rs` |
| E7 | `crates/hotreload-axum/src/host.rs`, examples |
| E8, E10 | `crates/hotreload/src/builder.rs`, `HOT_RELOAD.md` |
| E9 | `crates/hotreload-cli/src/main.rs`, `hotreload-axum/src/host.rs` |
| E11 | `loader.rs` |
| E12 | `crates/iron/src/logging.rs` |
| E13 | `crates/iron/src/session.rs` |
| E14 | `crates/iron/src/http.rs` |
| E15 | `crates/iron/src/view/mod.rs`, `view/engine.rs` |
| E16, E17 | `watch.rs`, `Cargo.toml` features |
| E18 | `crates/hotreload/src/reloader.rs` |
| H1 | `watch.rs`, `builder.rs`, `cli/src/main.rs` |
| H2 | `builder.rs`, `loader.rs`, examples, `HOT_RELOAD.md` |
| H3 | `builder.rs`, `loader.rs` |
| H4, H5 | `protocol.rs`, `guest.rs`, `loader.rs`, `hotreload-axum/src/{host,guest}.rs`, `include/hotreload.h` |
| H6 | `hotreload/src/guest.rs`, `hotreload-axum/src/host.rs` |
| H7 | `guest.rs`, `loader.rs`, `hotreload-axum/src/host.rs`, example |
| H8 | `builder.rs`, new oracle module, CLI flag |
| H9 | `builder.rs`, `loader.rs`, `cli/src/main.rs` |

## Appendix C. Minimal v2 frame example

Request head for `GET /posts?page=2` with `accept: text/html`:

```
03 00 47 45 54                  method_len = 3, "GET"
0d 00 00 00 2f 70 6f 73 74 73 3f 70 61 67 65 3d 32   uri_len = 13, "/posts?page=2"
01 00                           one header
06 00 61 63 63 65 70 74         name_len = 6, "accept"
09 00 00 00 74 65 78 74 2f 68 74 6d 6c  value_len = 9, "text/html"
```

(Lengths are illustrative; the encoder writes little-endian `u16`/`u32`.) The body follows the pad byte, raw. A response frame repeats the 32-byte header with `http = 200` and a body length, then the response head (header list only; no method or URI). There is no base64 and no JSON.

## Appendix D. Open questions for the author

1. Is a `Response.body` type change from `Vec<u8>` to `Bytes` acceptable for 0.2? H4 can avoid it by keeping the v2 frame path out of `protocol::Response`, but the host bridge then has two response types.
2. Should `Profile::Fast` be a profile variant or a builder option? A variant matches `Profile`, but it is not a cargo profile; an option is clearer.
3. Is dynamic support (H2) acceptable as an example-only pattern rather than a builder feature? It needs a workspace layout, not just flags.
4. What is the minimum supported rustc for `-Csplit-debuginfo` and `lld`? Pin it in the CI matrix before advertising E8/H3.
5. Should the dev loop keep a retired generation forever when a handler is stuck (H5), or kill the process after a timeout? Leaking is safer; a dev tool may instead print a loud error and let the developer restart.

---

**End of specification.** No performance claim in this document is presented as achieved. The measured baseline is marked; everything else is a target with the benchmark that must prove it.

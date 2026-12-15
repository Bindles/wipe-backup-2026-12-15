# Hot reload handoff: keep, defer, cut

**For:** the iron maintainer
**Scope:** `crates/hotreload`, `crates/hotreload-axum`, `crates/hotreload-cli`
**Status:** decision document. No iron source file was changed.

The merged proposal list is too large for a development-only reload tool. This handoff says what to build now, what to wait on, and what to drop.

Rule used: (1) Does it shorten edit → see change? (2) Does it prevent a crash, leak, or lost work? (3) Is the pain measured? If an item fails all three, cut it.

## Short version

- **Build 8 items.** Small, local, measured costs.
- **Defer 6** until a named measurement shows the pain.
- **Cut or fold 13.** Most are boundary micro-optimisations, extra ABI surface, or iron server work that is not hot reload.
- **No breaking ABI change in v1.** Keep the current four symbols and JSON envelope. E5 adds two optional symbols; a v1 worker still loads.

## Measured baseline

Boundary, real crate, one Windows machine, `bench` profile:

| Run | Trip (4 KiB request + 18 KiB response) | Wire |
|---|---:|---:|
| Latest idle | **31.2 µs**, timed | 30,786 B |
| Earlier idle | 33.5 µs, timed | 30,786 B |
| Busy | 45.0 µs, sum of four codec rows | 30,786 B |

The 31.2 and 33.5 rows are timed end to end. The busy row is not; its log has no trip row. Use one run at a time.

Load, whole iron server: 114,765 req/s with logging off, 94,626 terse, 98,529 verbose. Logging costs 14–17 % throughput.

Runtime probe: four OS threads, one shared current-thread Tokio runtime, four 50 ms timers → **52.2 ms**. The guest runtime does **not** serialize requests. A 20 ms version took 30.9 ms because Windows timer granularity is ~15.6 ms.

Reload phases are **not measured**. Stage, link, `dlopen`, and first-request times below are targets or estimates.

## Build now (8)

1. **E1 — Stat-gated scan.** Cache `(len, mtime, change time, hash)` per path. Re-read only changed files. Re-hash recent mtimes for 2 s. Extend the skip list. Poll at 50 ms. Unix uses `ctime`; Windows uses `GetFileInformationByHandleEx` change time, or the 2 s window when unavailable. Proof: 1k/10k-file scan p50 < 5 ms.
2. **E2 — Settled wait.** `wait_settled(16 ms, 50 ms)`, one build in flight, dirty bit, drop a build whose fingerprint changed during the build. Proof: one build and one swap per save burst.
3. **E3 — Hard-link staging.** Link next to the artifact, copy on failure. **`--library` mode always copies** because an external builder can rewrite in place. Proof: 100 MB stage < 1 ms; both generations load.
4. **E4 — Unchanged artifact skip.** Hash the built artifact. Skip load/swap/warm when it equals the loaded generation. Comment-only saves still run cargo; they stop paying the rest.
5. **E5 — Warm and shutdown.** Optional `hot_reload_warm` and `hot_reload_shutdown`. Warm after load. Shut down the runtime on a dedicated thread before unload. Proof: first request after swap < 10 ms; no thread leak over 20 reloads.
6. **E6 — Empty-body fast path.** Check `size_hint().exact() == Some(0)`. Keep `Vec` bodies; do not migrate to `Bytes` in v1.
7. **E7 — Host-owned routes.** Document and example health, assets, favicon, source maps. Static requests leave the boundary.
8. **E8 — Fast dev profile.** `debuginfo=1`, split debug, lld/mold when present, `cargo --config` for this invocation only. Do not edit the user's manifest. This absorbs addendum A3 (`--config`), A4 (fast linker), D1 (debug info ↔ RSS), and the old H3.

Order: E1 → E2 → E3 → E5 → E8 → E4 → E6 → E7.

E1 makes the 50 ms poll affordable. E3 is a few lines with a certain win. E5 is correctness as much as speed. E8 is the one that can turn a multi-second rebuild into a short one.

## Defer until measured (6)

- **H1 — Dep-info watch set.** Trigger: users edit `include_str!` files outside the package, or unrelated edits reload. Simpler first: watch the package root minus `target`.
- **H2 — Thin worker with shared dependency dylibs.** Trigger: link > 1 s and > 50 % of reload after E8. This is the only hard item that shrinks link, artifact, load, and RSS together. It is also the riskiest: same toolchain, rpath/DLL path, dependency fingerprints, unload rules. Prototype behind `--split-deps`; keep static as default.
- **H4 — Protocol v2.** Trigger: boundary > 10 % of a real dev response, or large uploads are painful. 32 µs is invisible; E6 and E7 remove most of the benefit.
- **H5 — Async completion.** Trigger: a dev workflow saturates the blocking pool. Current-thread runtime plus `spawn_blocking` is fine for one developer.
- **H8 — rustc oracle.** Trigger: cargo floor > 500 ms. A shadow build system is not worth 100–300 ms.
- **E9 — Bind before build.** UX only. Add a pending 503 source if startup confusion remains.

## Cut or fold (13)

- **H3** split debug → folded into E8.
- **H6** route manifest → E7 covers the useful routes; a 404 costs 32 µs.
- **H7** state snapshot → a dev reload may reset state; the host owns the DB pool.
- **H9** stream/prefetch/overlap → estimated 10–50 ms; extra process complexity.
- **E10** cargo `--offline` → can break adding a dependency; estimated ~100 ms saved. Document `CARGO_NET_OFFLINE`.
- **E11** staged GC → E3 leaves directory entries; `Drop` removes them.
- **E12** logging sink → iron server throughput, not reload. Separate PR.
- **E13** lazy sessions → same.
- **E14** `normalize_path` `Cow` → 40 ns and a public API change.
- **E15** dev view cache → 5 µs parse in dev; reload dominates.
- **E16** OS events → E1 plus a 50 ms poll is enough; events add platform bugs.
- **E17** SIMD hash → E1 hashes only changed files.
- **E18** lock-free slot → tens of nanoseconds; not in the load bench.

E12–E15 are real iron work. They are just not hot reload. Move them to a separate iron performance document.

## Review of the second addendum

- **A1 pre-build input-hash skip — not the cargo-floor killer.** A comment edit changes the input hash, so cargo still runs. A1 only skips false positives (touch, formatter no-op, file outside the true input set). It needs C1 to know the true set; with C1 the watcher no longer fires for irrelevant files. Keep E4; treat A1 as an optional guard later.
- **A2 sccache — documentation only.** Useful for the first build after a clean, toolchain switch, or target-dir delete. The steady-state incremental build already avoids recompiling deps. Do not make it required.
- **A3 `--config` — good.** Fold into E8. It applies profile and linker flags without touching the manifest.
- **A4 fast linker — keep, narrower claim.** Use lld where installed; mold on Linux only. Do not recommend the unofficial mold Windows port; use lld-link on MSVC. Probe and fall back.
- **B split dependencies — the one hard option worth keeping.** Right that it shrinks all four cost centres; still high risk. Prototype after E8 and the reload bench.
- **C1 dep-info — good, not first.** Package-root watch covers most cases. C1 adds a parser and changes semantics: an edit to an unused `src` file no longer reloads.
- **C2 git baseline — incomplete as written.** `git ls-files` misses untracked new files. Use `git ls-files -z --cached --others --exclude-standard` if used. With E1, a full stat scan is cheap enough, so this is optional.
- **C3 inotify parent dirs — correct, but only if events exist.** E16 is cut. If events are added later, watch parent directories and filter by path.
- **D1 debug info ↔ RSS — fold into E8.** Linux only; Windows keeps debug info in the PDB.
- **D2 buffer pooling — cut.** Dev throughput does not need it.
- **D3 shared mapping — only exists if B lands.**
- **D4 madvise prefetch — cut.** Not visible next to `dlopen`.
- **D5 temp GC — cut.** E3 plus `Drop` is enough.
- **E1 connection broker — cut.** A wire-protocol proxy is a product. Put the pool in the host, or accept a reconnect.
- **E2 host view cache — cut.** 5 µs parse in dev; complexity is not justified.
- **E3 session-store note — keep as one docs line.** No code.
- **F1 sync fast path — cut.** Dispatching a blocking handler inline on the async runtime can stall unrelated requests. Keep `spawn_blocking`.
- **F2 warm connections — covered by E5.** The worker opens resources in the warm hook or handler construction.
- **G proof harness — keep, corrected thresholds.** Add RSS per retained generation, peak RSS over 20 reloads, cargo invocations per save, and artifact bytes. Detection p99 < 100 ms with a 50 ms poll; < 20 ms requires events. “No-op saves cost zero cargo” is only true for false positives.

## Phase plan

**Phase 0 — measure.** Apply the bench patch. Add the reload, watcher, and seam benches. Record the baseline.

**Phase 1 — ship the 8.** E1, E2, E3, E5, E8, E4, E6, E7. No breaking ABI change, no new required dependency.

**Phase 2 — data-gated.** H1 or the simpler package-root watch only if false reloads remain. E9 only if startup is confusing. Document sccache and linker setup. Re-run the reload bench.

**Phase 3 — optional.** Prototype H2 only if link is still > 1 s and > 50 % of reload. H4, H5, H8 stay deferred unless their triggers fire.

## Bench

```sh
git apply iron-boundary-bench.patch
cargo bench -p hotreload-cabi --bench boundary
cargo bench -p hotreload-cabi --bench boundary -- --smoke
```

Add a reload bench (edit one route file; split detect / cargo / build / link / stage / load / warm / first request), a watcher bench (1k and 10k files), and a seam bench (plain Axum vs seam v1, 8 and 64 connections, 1 MiB POST). Record RSS and temp-dir bytes after 20 reloads.

Acceptance: scan < 5 ms at 10k files; one build/swap per burst; 100 MB stage < 1 ms; first request < 10 ms; 20 reloads with zero dropped requests; existing tests pass.

Do not set a rebuild target until the reload bench shows the split.

## What would change these decisions

- H4: boundary > 10 % of a real dev response.
- H2: link > 1 s and > 50 % of reload after E8.
- H8: cargo floor > 500 ms.
- H5: more than 100 concurrent dev requests through the seam.
- H7: losing in-memory state blocks a real workflow.
- H1: edits to `include_str!` files outside the package.
- E16: idle CPU still visible after E1 and a 50 ms poll.

A negative measurement is a valid result. Park the item and record the number that stopped it.

---

No iron source file was modified. All improvement numbers are targets; only the baseline numbers above are measured.

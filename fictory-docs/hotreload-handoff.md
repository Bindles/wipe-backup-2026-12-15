# Hot reload handoff: keep, defer, cut

**For:** the iron maintainer
**Scope:** `crates/hotreload`, `crates/hotreload-axum`, `crates/hotreload-cli`
**Date:** December 2026
**Status:** decision document. No iron source file was changed.

This is the short version of a long review. The full proposal list grew too large for a development-only reload tool. This handoff says what to build now, what to wait on, and what to drop. It also checks the second research addendum (A1–G) against the code.

The rule used throughout:

1. Does it shorten edit → see change?
2. Does it prevent a crash, leak, or lost work?
3. Is the pain measured?

If an item fails all three, it is cut.

---

## 1. Short version

- **Build 8 items.** They are small, local, and attack the measured costs: polling, scanning, copying, linking, and the first request after a swap.
- **Defer 6 items** until a named measurement shows the pain. The thin worker (split dependencies) is the only hard item worth keeping as an option.
- **Cut or fold 13 items.** Most are boundary micro-optimisations, extra ABI surface, or iron server performance that does not belong in the reload tool.
- **No breaking ABI change in v1.** Keep the current four symbols and JSON envelope. E5 adds two optional symbols (`hot_reload_warm`, `hot_reload_shutdown`); a v1 worker still loads. A second wire format is a permanent maintenance cost for a tool one developer uses locally.

The one-sentence reason: a reload tool can spend 200 ms per reload, but it cannot spend a week of maintenance per feature or risk a crash for a 30 µs gain.

---

## 2. What is measured

Boundary, real crate, same Windows machine, `bench` profile:

| Run | Trip (4 KiB request + 18 KiB response) | Wire | 18 KiB memcpy |
|---|---:|---:|---:|
| Latest idle | **31.2 µs**, timed | 30,786 B | 94 ns |
| Earlier idle | 33.5 µs, timed | 30,786 B | 123 ns |
| Busy | 45.0 µs, **sum of four codec rows** | 30,786 B | — |

The 31.2 and 33.5 rows are timed end to end. The busy row is not: its log has no `trip` or `copy` row, so 45.0 is the arithmetic sum and its memcpy cell is empty. Use one run at a time; the spread shows why.

Load, whole iron server (40,000 requests, 8 connections):

| Logging | req/s | p50 | Cost |
|---|---:|---:|---:|
| Off | 114,765 | 60.0 µs | — |
| Terse | 94,626 | 68.4 µs | −17.5 % |
| Verbose | 98,529 | 66.9 µs | −14.1 % |

Runtime concurrency probe: four OS threads, one shared current-thread Tokio runtime, four 50 ms timers → **52.2 ms**, not 200 ms. The guest runtime does **not** serialize requests. A 20 ms version took 30.9 ms because Windows timer granularity is ~15.6 ms.

Reload phases are **not measured**. There is no reload bench yet. Stage, link, `dlopen`, and first-request times below are estimates or targets, not results.

Request-edge rows for context: dispatch GET `/` 4.18 µs, signed-in 5.42 µs, plain Axum 2.18 µs. The 32 µs boundary is larger than the handler, but a developer cannot see 32 µs.

---

## 3. Build now (8 items)

| ID | Change | Why it is worth it | Proof |
|---|---|---|---|
| E1 | Stat-gated scan: cache `(len, mtime, change time, hash)` per path; re-read only changed files; 2 s recent-mtime rehash; extend skip list; poll at 50 ms | Removes idle reads and makes a 50 ms poll cheap. Biggest detection win for little code. | Watch bench, 1k and 10k files: p50 scan < 5 ms steady state; existing tests pass. Unix uses `ctime`; Windows uses `GetFileInformationByHandleEx` change time, or the 2 s window when unavailable. |
| E2 | `wait_settled(16 ms, 50 ms)`, one build in flight, dirty bit, drop a build whose fingerprint changed during the build | Stops build storms and stale swaps. No new dependency. | One build and one swap for a 10-file burst; unit test with a delayed second write. |
| E3 | Hard-link staging; copy fallback; **`--library` mode always copies** | A 100 MB staging copy becomes one directory entry. Cargo writes a new inode, so the old generation keeps its bytes. | 100 MB stage < 1 ms; two reloads load both generations; in-place rewrite test uses copy. |
| E4 | Hash the built artifact; skip load/swap/warm when it equals the loaded generation | Comment-only saves still run cargo, but they stop paying stage/load/warm. | Reload bench: no swap on a byte-identical rebuild. |
| E5 | Optional `hot_reload_warm` and `hot_reload_shutdown`; warm after load; off-thread runtime shutdown before unload | The first request after a swap is the one the developer watches. The current lazy `OnceLock` runtime never drops. | First-request p50 after swap < 10 ms; 20 reloads with no thread leak. |
| E6 | Empty-body fast path (`size_hint().exact() == Some(0)`); keep `Vec` bodies | Removes body stream machinery for the common GET. Tiny change. Do **not** migrate `Request::body` to `Bytes` in v1. | Boundary GET row; request bench unchanged. |
| E7 | Document and example host-owned routes: health, assets, favicon, source maps | Static requests leave the boundary entirely. Often the largest browser-visible win per line. | 1,000 asset requests through host vs fallback. |
| E8 | Fast dev profile: `debuginfo=1`, split debug, lld/mold when present, `cargo --config` for this invocation only | Link time and image size. The real fix for slow rebuilds. Do not edit the user's manifest. | Reload bench: build/link and artifact bytes, default vs fast. |

E8 absorbs the second addendum's A3 (`--config`), A4 (fast linker), D1 (debug info ↔ RSS), and the old H3 (split debug). Keep the package's `opt-level`; only override debug info and linker flags.

**Order:** E1 → E2 → E3 → E5 → E8 → E4 → E6 → E7.

E1 is first because it makes the 50 ms poll affordable. E3 is second because it is a few lines with a large, certain win. E5 is correctness as much as speed. E8 is the one that can turn a multi-second rebuild into a short one.

---

## 4. Defer until measured (6 items)

| ID | Item | Build it only when | Simpler alternative |
|---|---|---|---|
| H1 | Dep-info-exact watch set | Users edit `include_str!` files outside the package, or unrelated edits cause reloads | Watch the package root (minus `target`) with E1. Add `--watch` for extra roots. |
| H2 | Thin worker with shared dependency dylibs | Link is > 1 s **and** > 50 % of reload wall time after E8 | Static link plus split debug and lld/mold. Document the pattern; do not make it the default. |
| H4 | Protocol v2 binary frame and raw bodies | Boundary is > 10 % of a real dev response, or large uploads are painful | E6 empty-body path and E7 host assets remove most of it. 32 µs is invisible. |
| H5 | Async completion ABI and fixed worker pool | A dev workflow saturates the blocking pool (many concurrent requests) | Current-thread guest runtime plus `spawn_blocking` is fine for one developer. |
| H8 | rustc fast path with cargo as oracle | Cargo's floor is > 500 ms on the example app | Keep cargo. Use a warm target dir. |
| E9 | Bind listener before the first build | Startup refusal confuses users | Pending source with 503. UX only, not speed. |

H2 is the only hard item that shrinks link time, artifact size, load time, and RSS together. It is also the riskiest: same-toolchain rule, rpath/DLL search path, dependency version fingerprints, and unloading rules. Prototype it behind `--split-deps` only after the reload bench proves link time is the dominant term. It is not a first move.

---

## 5. Cut or fold (13 items)

| Item | Why cut | What replaces it |
|---|---|---|
| H3 split debug as a separate project | It is flags, not a project | E8 |
| H6 route manifest and host 404/405 | E7 covers the useful routes; a 404 costs 32 µs | E7 |
| H7 state snapshot and host services | A dev reload may reset state; the host already owns the DB pool | Docs: keep infrastructure in the host |
| H9 stream cargo JSON, prefetch, overlap | Estimated 10–50 ms, extra process complexity | None needed |
| E10 cargo `--offline` | Can break adding a dependency; estimated ~100 ms saved | Document `CARGO_NET_OFFLINE` |
| E11 staged-file GC | Hard links are directory entries; `Drop` removes them | E3 |
| E12 logging sink | Iron server throughput, not reload | Separate iron core PR |
| E13 lazy sessions | Same | Separate iron core PR |
| E14 `normalize_path` `Cow` | 40 ns and a public API change | None |
| E15 dev view cache | 5 µs parse in dev; reload dominates | None |
| E16 OS-event watching | E1 plus a 50 ms poll is enough; events add platform bugs | E1 |
| E17 SIMD hash | E1 hashes only changed files | E1 |
| E18 lock-free generation slot | Tens of nanoseconds; not in the load bench | Profile only if H5 makes concurrency real |

The iron-core items E12–E15 are real work. They are just not hot reload. Move them to a separate iron performance document so the reload tool stays small.

---

## 6. Review of the second addendum (A1–G)

The addendum has good material, but four claims need correction.

### A1. Pre-build input-hash skip — **not the cargo-floor killer**

A comment edit changes the input file's content and therefore its hash. A1 would still run cargo. It only skips when the watcher fires but the true build inputs did not change: a touch, a formatter no-op, or a file outside the input set. That is a false-positive guard, not a way to skip cargo for real edits.

To know the true input set, A1 needs C1 (dep-info) first. With C1, the watcher no longer fires for irrelevant files, so A1 adds little. Keep E4 (artifact hash after build) and E1. Treat A1 as a small optional guard after C1, not a ★★★★★ item.

### A2. sccache — documentation only

Worth a docs note for the **first** build after `cargo clean`, a toolchain switch, or a target-dir delete. The steady-state incremental build already avoids recompiling deps. Do not make it a required builder feature; a wrapper can interfere with incremental builds and adds a failure mode.

### C2. Git-tracked baseline — incomplete as written

`git ls-files` lists **tracked** files. A new module is untracked until `git add`, so the watcher would miss the most common "new file" save. If used, run:

```sh
git ls-files -z --cached --others --exclude-standard
```

That includes untracked files while respecting `.gitignore`. With E1, a full stat scan is cheap enough, so this is optional, not a "do now" item.

### C3. inotify parent directories — correct, but only if events exist

The inode trap is real. If an event backend is added later, watch parent directories non-recursively and filter by path. This handoff cuts E16, so C3 is a design note for later, not current work.

### A4. Fast linker — keep, with a narrower claim

Use `lld` where it is installed, and `mold` on Linux when present. Do not recommend the unofficial mold Windows port as a supported path; use `lld-link` on MSVC and probe at build time. Fall back silently to the default linker. Fold this into E8.

### B. Split dependencies — the one hard option worth keeping

The analysis is right that B shrinks link, artifact, load, and RSS at once. It is still an L-effort, high-risk change. Keep it as an opt-in prototype **after** E8 and the reload bench. The static path stays the default.

### C1. Dep-info watch set — good, but not first

It is the correct structural fix for false reloads and `include_str!`. It needs a parser, rebuilds the watch list after each build, and changes semantics (an edit to an unused `src` file no longer reloads). Do the package-root watch first; add C1 when the simpler version is not enough.

### D1–D5. Memory items

- **D1** (debug info ↔ RSS) is free with E8 on Linux. Windows keeps debug info in the PDB. Fold it in.
- **D2** buffer pooling: cut. Dev throughput does not need it.
- **D3** shared dependency mapping: only exists if B lands.
- **D4** madvise prefetch: cut. Unmeasurable next to `dlopen`.
- **D5** temp GC: cut. E3 plus `Drop` is enough.

### E-tier. Cross-generation state — cut

- **E1 connection broker:** a wire-protocol proxy is a product, not a dev-tool feature. Put the DB pool in the host, or accept a reconnect after reload.
- **E2 host view cache:** 5 µs parse in dev. The complexity is not justified.
- **E3 session-store note:** keep as one line in the docs. No code.

### F1/F2. Request path

- **F1** sync fast path: cut. Dispatching a blocking handler inline on the async runtime is a good way to stall unrelated requests. Keep `spawn_blocking`.
- **F2** warm connections: already covered by E5. The worker can open its own resources in the warm hook, or in handler construction.

### G. Proof harness — keep, with corrected thresholds

Keep every metric. Add:

- **RSS per retained generation** and peak RSS across 20 reloads.
- **Cargo invocations per save burst.**
- **Artifact bytes** for each reload.

Correct two thresholds:

- Detection p99 **< 100 ms** with a 50 ms poll. **< 20 ms** requires event watching, which this handoff cuts.
- "No-op saves cost zero cargo" is only true for false positives. A comment edit changes the input hash and still needs cargo; E4 only skips the load.

---

## 7. Bench plan

The boundary bench is ready as `iron-boundary-bench.patch`. It applies cleanly to the analysed commit.

```sh
git apply iron-boundary-bench.patch
cargo bench -p hotreload-cabi --bench boundary
cargo bench -p hotreload-cabi --bench boundary -- --smoke
```

Add three harnesses before claiming any reload gain:

1. **Reload:** edit one route file, then split detect / cargo / build / link / stage / load / warm / first request. p50 and p90 over 7–10 samples.
2. **Watcher:** 1k and 10k files, scan p50/p99, watch-set size.
3. **Seam:** plain Axum vs seam v1, 8 and 64 connections, plus a 1 MiB POST.

Also record RSS and temp-dir bytes after each of 20 reloads. The headline memory number is **RSS per retained generation**, as the addendum says.

Acceptance for the 8 kept items:

- Scan < 5 ms at 10k watched files.
- One build and one swap per save burst.
- 100 MB stage < 1 ms.
- First request after swap < 10 ms.
- 20 reloads under load: zero dropped requests.
- Existing reload, watch, and C-ABI tests pass unchanged.

Do not set a rebuild target until the reload bench shows the split. If link is not dominant, H2 is not the answer.

---

## 8. Phase plan

**Phase 0 — measure.** Apply the bench patch. Add the reload, watcher, and seam benches. Record the baseline on the example app.

**Phase 1 — ship the 8.** E1, E2, E3, E5, E8, E4, E6, E7. No ABI change, no new required dependency. This is the whole first release.

**Phase 2 — data-gated.** Add H1 or the simpler package-root watch only if false reloads remain. Add E9 only if startup is confusing. Document sccache and linker setup. Re-run the reload bench.

**Phase 3 — optional.** Prototype H2 behind `--split-deps` only if link is still > 1 s and > 50 % of reload. H4, H5, H8 stay deferred unless their triggers fire.

---

## 9. What would change these decisions

- **H4:** a real dev page shows the boundary above 10 % of response time, or large uploads are a daily workflow.
- **H2:** link time is above 1 s and above half of reload after E8.
- **H8:** cargo's floor is above 500 ms on the example app.
- **H5:** a dev workflow runs more than 100 concurrent requests through the seam.
- **H7:** losing in-memory state blocks a real workflow.
- **H1:** users edit `include_str!` files outside the package root.
- **E16:** idle CPU is still visible after E1 and a 50 ms poll.

A negative measurement is a valid result. Park the item and record the number that stopped it.

---

## 10. Files

- `iron-boundary-bench.patch` — the bench harness and its `[[bench]]` entry. Applies to the analysed commit.
- This handoff is self-contained. It is the decision layer; use the patch to reproduce the boundary baseline.

No iron source file was modified. The bench lives only in the patch.

---

*Prepared from a code review, a real-crate codec bench, the iron request/load benches, and a runtime concurrency probe. All improvement numbers are targets; only the baseline numbers in §2 are measured.*

# Reload benchmark plan

**Purpose:** measure one save → served cycle and split it into detect, build, link, stage, load, warm, swap, and first request. This plan defines the fixture, the timing points, the pass/fail gates, and the output. It does not implement the benchmark.

**Scope:** `crates/hotreload`, `crates/hotreload-cli`, `crates/hotreload-axum`. The boundary codec bench is separate and already exists.

---

## 1. What the benchmark must answer

1. Where does a reload spend its time on a realistic worker?
2. Does a change meet the gates in the spec?
3. Does a reload keep the old generation serving, and does the new generation serve the edited code?
4. Does memory or the temp directory grow across 20 reloads?
5. Is link time large enough to justify the thin-worker prototype (H2)?

If a phase cannot be measured without changing behaviour, mark it `null`. Do not estimate it and report it as measured.

---

## 2. Fixtures

Two workers, built once before timing:

| Fixture | Content | Use |
|---|---|---|
| `tiny` | `export_handler!`, one route, no framework | Logic, phase isolation, fast iterations |
| `real` | Axum + iron + serde + templates, 3 routes, one `/bench` route | Headline numbers, link weight, first request |

The `real` worker must be close to what a user runs. Do not benchmark a copied harness. Do not add a DB dependency just to make the link heavy; record the artifact size instead.

Each worker exposes:

```text
GET /bench -> BENCH_MARKER
```

`BENCH_MARKER` is a `const &str` that the benchmark changes on each sample. The response body must equal the marker. This proves the new generation is serving, not a cached response.

Profiles:

- `dev` (default): what users run today.
- `fast`: after E8, for comparison. Report both; gate the default.

Target directory stays warm. Do not run `cargo clean` between samples. Build both fixtures once before the first sample.

---

## 3. Timing points

One monotonic clock (`Instant`) in the benchmark process. The child cargo/linker times come from wrappers; the parent records wall time around them.

| Phase | Start | End | Notes |
|---|---|---|---|
| **Detect: first seen** | `fs::write` returns (file closed) | First different fingerprint is seen | Includes poll interval and scan. Bench-only `wait_timed` returns `WaitOutcome { first_seen, settled }`; current `wait()` has no settled value. |
| **Detect: settled** | First seen | Quiet window (50 ms) elapses with no further change | Only exists after E2. `settled = first_seen + quiet + final scan`. |
| **Validate** | Build returns | Fresh fingerprint is compared with the build-start fingerprint | E2 stale-build check. `null` before E2. |
| **Build** | `CargoBuilder::build` call | Cargo process exits and the artifact path is returned | Includes cargo startup, manifest check, rustc, and link. |
| **Link** | Final worker linker starts | That linker exits | Subset of build. Select by the linker output path equal to the worker artifact, not every linker in the build. Never add it to build. |
| **Artifact hash** | Hash starts | Hash returns | E4 check. `null` before E4. |
| **Stage** | `stage()` starts | Staged path is returned | Hard link or copy. |
| **Load** | `Generation::open` starts | ABI/protocol checks and symbol lookups pass | `dlopen`, relocations, symbol lookup. |
| **Warm** | `hot_reload_warm` call | It returns 0 | `null` when the worker has no export. |
| **Swap** | Publish call starts | The new generation is current | Pointer swap only. |
| **First request** | TCP connect or first byte sent | Last body byte received | New connection, keep-alive off, localhost. Body must equal the marker. |
| **Total** | `fs::write` returns | First request body complete | `detect_used + validate + build + artifact_hash + stage + load + warm + swap + first`. Build includes link; do not add link again. Report `residual = total - components`. |

### Detect has two numbers, and a baseline mode

The E2 settled wait has a 50 ms quiet window. A single "detect < 50 ms" gate would contradict that window. Report both:

- **First seen:** poll + scan. Gate: p50 ≤ 50 ms (T1, 21 samples). Report p90; p99 comes from the 100-save detection microbench, not from 21 reloads.
- **Settled:** first seen + quiet + final scan. The spec's p99 < 100 ms is applied here, because this is when the CLI builds. Measure it in the 100-save microbench; T1 reports p50/p90. This is a deliberate reading of the spec, not a second spec number.

The total uses **`detect_used`**:

- Before E2, `detect_used = first_seen` (current `wait()` returns on the first change); `settled = null`.
- After E2, `detect_used = settled`.

This lets the baseline and the improved loop use the same total formula. Record which mode ran.

### Link split

Cargo does not report linker time directly in a stable, portable field. Use this order:

1. **Linker wrapper, preferred.** Pass a wrapper as the linker. The wrapper records `Instant` before and after the real linker, the argv, and the output path, then writes one JSON line. A cargo build runs several linkers (build scripts, proc macros, the final cdylib); keep only the invocation whose output path resolves to the worker artifact. Ignore the others, or report their sum as `link_other`. Measure the wrapper's overhead with a trivial link and report `link_raw`, `wrapper_overhead`, and `link_net`; do not silently subtract. Report `link` only when the final invocation is identified.
2. **Cargo timing output, fallback.** Parse `cargo build --timings` if the installed cargo exposes a machine-readable form. If it includes the final worker link, use it; otherwise leave `link` null.
3. **No link split.** Report `build` only and mark `link: null`. Do not use "build minus compile" guesses.

The wrapper must not change the linker flags, the artifact, or the output. Test it on the tiny fixture first.

### First request

Two variants:

- **Warm first request:** after `hot_reload_warm`, on a fresh TCP connection. This is the E5 gate.
- **Cold first request:** when the worker has no warm export. Report it separately; it includes runtime/router construction.

Use a local HTTP client with a fixed 5 s timeout. Count a 5xx, a connection error, a timeout, or a body mismatch as a failure.

---

## 4. Test cases

| Test | Procedure | Samples | Purpose |
|---|---|---|---|
| T1 baseline | Change the marker in one route file; wait; reload; request `/bench` | 7 edits × 3 sessions | Headline phases, dev profile |
| T2 fast profile | Same as T1 with E8 flags | 7 × 3 | Compare link and artifact size |
| T3 touch | `touch` a watched file; do not change bytes | 20 | No build, no swap |
| T4 burst | 10 marker writes, 10 ms apart | 5 bursts | One build, one swap, latest marker |
| T5 editor replace | Write a temp file, rename over the route | 10 | Atomic-save detection |
| T6 artifact hash | Record hash before and after each build | all | E4: if equal, assert no swap; if not, record and do not fail |
| T7 old generation | `/slow` blocks on a test gate after it captures the old marker. Start it, trigger reload, request `/bench` during the build, wait for the swap, release the gate, then request `/bench` again | 5 | Old marker during build and from the held request after swap; new marker after |
| T8 under load | 4 clients request `/bench` every 50 ms across 20 reloads | 20 reloads | Drops, 5xx, temp |
| T9 build failure | Introduce a syntax error; attempt reload | 3 | Old generation serves; no swap; process alive |
| T10 v1 worker | Old fixture through the v1 path | 1 | Compatibility, not performance |
| T11 retained RSS | After 5 warmups, keep one in-flight request blocked on a gate for each of 10 generations (this pins each generation); measure private bytes after each | 10 generations | RSS slope per retained generation |
| T12 100 MB stage | Call `stage()` on a synthetic 100 MB file; hard link and copy variants; gate the hard link only | 5 | The spec's 100 MB staging gate |

T1–T2 use a real code change, not a comment. A comment may produce an identical artifact on one toolchain and a different one on another; do not assume it.

---

## 5. Pass/fail gates

Absolute gates apply on the reference machine (Windows, 12 logical cores, AC power, no other cargo running). On other machines, apply the regression gate and report absolute numbers without claiming the absolute gate. A gate tied to an item (E2, E3, E5, E8) is evaluated after that item lands; the baseline is expected to fail some of them. Record which item state produced each row.

| Gate | Threshold | Applies to | Source |
|---|---:|---|---|
| Detect: first seen p50 | ≤ 50 ms | T1, real fixture, dev | Spec §0 |
| Detect: settled p99 | ≤ 100 ms | 100-save detection microbench, after E2 | Spec §8, applied to settled |
| Scan, 10k files, p50 | < 5 ms | Watcher microbench | Spec E1 |
| Stage, 100 MB artifact | < 1 ms | **Synthetic 100 MB file only**; N/A on a 46 MB fixture | Spec E3 |
| Post-build: stage + load + warm + swap | < 20 ms | **100 MB worker only**; N/A on the real fixture | Spec §0 |
| First request after warm p50 | < 10 ms | Real fixture | Spec E5 |
| Builds per save burst | exactly 1 | T4 | Spec E2 |
| Swaps per save burst | exactly 1 | T4 | Spec E2 |
| Drops / 5xx over 20 reloads | 0 | T8 | Spec §8 |
| Wrong marker after swap | 0 | All | Correctness |
| Failed build leaves old generation | 100 % of T9 | T9 | Spec invariant |
| Existing tests | pass | All | Spec §8 |
| Regression, any phase | ≤ 1.10 × baseline median | All | Plan guard |
| Temp files after 20 reloads | ≤ reloads + 2, no monotonic growth | T8 | Plan operationalization; spec says “bounded” |
| RSS slope, retained generations | < 50 MB per generation | T11 | Addendum target; Plan test |
| Total reload, mid-size worker | report; stretch < 1 s | Real fixture | Addendum stretch, not a spec gate |

The real fixture is about 46 MB. The spec's 100 MB stage and post-build gates need a 100 MB artifact. Do not apply them to a 46 MB result. Run T12 for the stage number and mark the reload table `N/A`; load and warm on 100 MB are not measured by this bench. State that limit in the report.

Gates that the spec does **not** set:

- No absolute build or link time. The spec says measure the split first. Link share is a decision input for H2, not a pass/fail.
- No total reload time. Do not invent one. The 1 s figure belongs to the addendum and is a stretch.
- No throughput gate here. The seam bench covers throughput separately.

Where the spec gives no percentile, the plan gates p50 and reports p90. If an absolute gate fails because the machine is slower, say so. Do not relax it silently.

### Conditional gates

- **E4 unchanged artifact:** if the hash is equal, `swap == 0` and `warm == 0`; if the hash differs, the swap is allowed and the sample is not a failure. Count how often the hash is equal; do not promise it for comment edits.
- **Warm:** if the worker has no `hot_reload_warm`, `warm` is `null`; the first-request gate uses the cold variant and is reported separately, not failed.
- **Link:** if no wrapper works, `link` is `null`; H2 stays deferred.
- **100 MB gates:** N/A on the 46 MB real fixture. T12 measures staging only; load and warm on 100 MB need a separate 100 MB worker and are not claimed here.
- **Held old generation:** a request that started on the old generation and is released after the swap may return the old marker. That is correct. The “wrong marker” gate applies to fresh requests after the swap.

---

## 6. Statistics and controls

- **T1/T2:** 7 edits per session, 3 sessions = 21 samples. Discard the first sample (cold). Report median, p90, min/max. Do not report p99 from 21 samples.
- **Detection microbench:** 100 saves with the watcher only. Each save writes different bytes. Report first-seen p50/p90/p99 and settled p50/p90/p99. This is the only p99 detection number.
- **T11:** 5 warmup reloads, then hold one blocked request for each of 10 generations so each `Arc<Generation>` stays alive. A copied response body is not enough; it does not pin the generation. Report private bytes after each and the slope in bytes per generation. Do not use a strict “monotonic” rule; allocator caching can move the number.
- **Order:** all T1 samples first, then T2; or alternate sessions. Do not interleave builds from different profiles in one target dir without recording it.
- **Edit content:** increment a counter; write `BENCH_MARKER = "sample-N"`. Use different bytes every sample. Sleep 1 s **before** the write, not after it, so the timestamp starts at the write and the new mtime is later than the previous sample. A sleep after the write would be counted as detect time.
- **Build state:** warm target dir, same rustc, same features, same profile. Record `rustc -vV`, git commit, feature set, artifact bytes.
- **Network:** localhost, one connection, keep-alive off for the first request. No internet.
- **Outliers:** keep them. A 3 s outlier is a result. Report it.
- **Environment:** AC power, no other cargo, no browser load. Record CPU model and OS.

---

## 7. Instrumentation plan (no code yet)

Preferred: one code path, observed.

- Add a bench-only `Phase` enum and a `PhaseObserver` trait: `fn phase(&mut self, phase: Phase, elapsed: Duration, meta: &Meta)`.
- Add `Reloader::reload_observed(&self, observer)` under `#[cfg(feature = "bench")]`. The normal `reload_from` calls the same internal function with a no-op observer. This keeps the benchmark on the real path.
- The CLI gets `--bench-json <path>`; it writes one JSON object per phase. When the flag is absent, there is no observer and no cost.
- Link timing is an environment hook for the builder: `HOTRELOAD_LINK_LOG=<path>`. The builder passes the wrapper as the linker only when the variable is set. The wrapper writes `{start_ns,end_ns,argv}`.
- The bench harness is `crates/hotreload/benches/reload.rs`, `harness = false`, dependency-free, in the style of `boundary.rs`.

Fallback: if the observer would change the API too much, drive the components directly (`Watcher`, `CargoBuilder`, `stage`, `open`, warm, publish). Label that as a component bench, and validate total with T1 through the real CLI.

### JSON fields

```json
{
  "run": "2026-12-12T00:00:00Z",
  "sample": 3,
  "phase": "stage",
  "duration_us": 812,
  "artifact_bytes": 48234496,
  "marker": "sample-3",
  "cargo_exit": 0,
  "generation": 4,
  "rss_kb": 182344,
  "temp_bytes": 4096
}
```

One line per phase. A summary table is printed at the end. Keep the raw JSONL; it is the evidence.

---

## 8. Output

Per run:

Example output only. These numbers are illustrative, not measured. Header: `fixture=real profile=dev artifact=46.0 MB`.

```text
phase        p50      p90      min      max   gate
detect       16.2     49.8     15.1    51.0   p50 <= 50 ms (first seen)
settled      67.4     99.1     66.0   104.2   p99 <= 100 ms (used)
build       842.0   1102.0    790.0  1210.0   report
link        310.0    390.0    280.0   410.0   report (subset)
validate      0.2      0.3      0.1     0.4   report
hash          0.4      0.6      0.3     0.7   report
stage         0.3      0.8      0.2     1.1   report; N/A for 100 MB
load          8.1     12.0      7.0    13.0   report
warm          2.2      4.0      1.8     5.0   report
swap          0.1      0.2      0.1     0.3   report
first         1.8      3.1      1.4     3.9   p50 < 10 ms
other         5.5      7.0      3.0     8.0   residual
total       928.0   1190.0    870.0  1310.0   report
```

`settled + validate + build + hash + stage + load + warm + swap + first = 922.5`; `total = 928.0`; `other = 5.5`. The `detect` row is not added to the total; the `settled` row is. The `link` row is a subset of `build` and is not added. The report must show a residual, not force the components to add up exactly.

Also print:

- Artifact bytes and link share (`link / build`).
- Builds and swaps per burst.
- Drops, 5xx, wrong markers.
- RSS after each reload and the slope.
- Temp files/bytes.

---

## 9. Failure handling

The harness fails the run, with a clear message, when:

- A build succeeds but the first request returns the old marker.
- A successful swap returns a 5xx or a body mismatch.
- A failed build replaces the generation.
- A burst produces more than one build or more than one swap.
- A 20-reload run drops a connection or returns a 5xx.
- RSS slope over the 10 retained generations is above 50 MB per generation, or the process runs out of memory.
- Temp files grow on every reload (T8).
- A phase exceeds 120 s or the child does not exit.

A failed absolute gate is a result, not a crash. Print it, keep the JSONL, and mark the run failed for that gate.

---

## 10. Order of work (after this plan)

1. Add the tiny fixture and marker route. Verify the response changes.
2. Add the observer and `--bench-json`. Run T1 on the current code.
3. Add the linker wrapper. Verify `link < build` on every sample.
4. Add the watcher microbench. Gate E1.
5. Add T3–T6 (touch, burst, replace, hash).
6. Add T7–T8 (old generation, 20 reloads under load).
7. Add T11–T12 (retained RSS, 100 MB stage).
8. Run 3 sessions on the reference machine. Record the baseline.
9. Only then land E1/E2. Re-run and compare.
10. Re-run with E8. Decide H2 from the link share, not from a guess.

## 11. Open questions

- Does the installed cargo expose link time in `--timings`? If yes, drop the wrapper.
- The real worker is about 46 MB, so T12 covers the 100 MB stage gate. Load and warm on a 100 MB worker are still unmeasured; do not claim the 100 MB post-build gate.
- How often is a rebuilt artifact byte-identical? Measure T6 before promising E4 for comment edits.
- Is RSS private working set or VmRSS comparable across Windows and Linux? Pick one metric per OS and say which.
- Can the linker wrapper run on Windows GNU and MSVC without changing flags? Test before relying on `link`.

---

*Plan only. No benchmark code, fixture, or iron source is changed by this document.*

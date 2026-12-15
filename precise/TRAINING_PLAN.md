# Champion Training Plan - LeetCode, 30+ hrs/week

Premise: you have serious time but no diagnosis yet. The system below turns raw hours into
deliberate practice. Every week ends with numbers, not vibes.

## The daily structure (non-negotiable, ~6h/day, 5 days + 1 contest day)

1. **Timed drill - 1h.** 2-3 problems from your current pattern deck, solved from memory,
   under contest timer. No editor autocomplete, no IDE debugging - pen/paper or plain editor.
2. **Deep work - 2h.** 2-3 problems at your stretch difficulty (one level above comfort).
   Struggle budget: 25 min solo before the hint, then 15 min with the hint, then full
   reconstruction from a blank file.
3. **Postmortem - 1h.** Rewrite every problem you struggled on from scratch. Log errors into
   the error log (see error_log.md). Wrong answers are the curriculum.
4. **Spaced repetition - 1h.** Re-solve 4-6 problems from your solved log at 1d, 3d, 7d, 21d
   intervals. Fast reps count; slow reps mean the pattern hasn't stuck.
5. **Contest day - weekly.** One timed 2h virtual contest (past weekly contests), ranked.
   Sunday evening. No pausing. Penalty discipline: every wrong submission counts against you.

## The eight pillars (pattern deck)

| # | Pillar | Core problems to internalize |
|---|--------|------------------------------|
| 1 | Hashing & prefix sums | Two Sum, Subarray Sum Equals K, Group Anagrams |
| 2 | Two pointers & sliding window | 3Sum, Trapping Rain Water, Longest Substring Without Repeating, Min Window Substring |
| 3 | Monotonic stack/queue | Daily Temperatures, Largest Rectangle in Histogram, Sliding Window Maximum |
| 4 | Binary search & answer-on-search | Koko Eating Bananas, Search Rotated, Median of Two Sorted Arrays |
| 5 | Graph traversal & union-find | Number of Islands, Clone Graph, Course Schedule, Number of Provinces |
| 6 | DP families (linear, grid, knapsack, intervals, digit) | Coin Change, LIS, Edit Distance, Decode Ways, House Robber family |
| 7 | Heap & greedy exchange | Top K Frequent, Merge K Lists, Task Scheduler, Meeting Rooms II |
| 8 | Bit manipulation & math | Single Number, Count Primes, XOR pairs, fast exponentiation, modular arithmetic |

## 12-week arc

- **Weeks 1-2: Diagnosis + pillars 1-3.** Baseline contest, build the error log, daily drill starts.
- **Weeks 3-4: Pillars 4-5.** Binary search on answers and graph modeling - the most undertrained pillars.
- **Weeks 5-6: DP bootcamp.** Every DP family, top-down then bottom-up, reconstruction required.
- **Weeks 7-8: Speed + contest execution.** Time-boxed medium sets (max 20 min each), wrong-submission penalty drill.
- **Weeks 9-10: Hards on your two weakest pillars** (chosen from the error log, not guesses).
- **Weeks 11-12: Championship simulation.** Weekly 2h contests under real rules; target: -75% solve rate on mediums at -15 min average, hards from the pattern deck at -40 min.

## Scoreboard (updated every Sunday in progress_tracker.md)

- Solve rate per difficulty over the last 20 contests/problems.
- Average time-to-solution per difficulty.
- Wrong submissions per problem (goal: < 0.5).
- Error log category mix - if "pattern misidentification" is > 40% of entries, the drill
  structure isn't working yet.
- Spaced-rep pass rate at 7d and 21d.

Rule: no new pillar until the previous one's spaced-rep pass rate is - 90% at 7 days.

## Tools (scripts/ - verified working)

- `scripts/spaced_rep.ps1` - run daily at the start of the session: `add "Problem" pillar` when you solve
  something, `due` to see today's reps, `pass`/`fail` to record outcomes, `report` for the 90% gate check.
  Data lives in `solved_log.json` (created automatically on first use).
- `scripts/weekly_review.ps1` - run every Sunday: prints the error-log category counts for the last 7 days
  and the top two, which set the next week's focus. Reads `error_log.md` directly.
- `samples/` contains labeled example data from the verification runs - never feed it as your own results.
- `scripts/contest_tracker.ps1` - run each Sunday after contest day: parses contest_log.md, computes the 4-contest moving averages, checks them against the tier targets, and shows the trend once history is deep enough. Verified end-to-end against sample data.
- `scripts/sunday_review.ps1` - one command every Sunday: runs all three tools against the real files with the placed tier. Verified against samples and against the empty production files.

- `complexity_reference.md` - the pre-coding target-complexity table: write "n = ..., target = ..., my plan = ..." before every timed drill and contest problem; any mismatch becomes a C-category error-log entry.

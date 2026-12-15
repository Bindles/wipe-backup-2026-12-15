# Progress Tracker

Status: placed - Tier C, from LeetCode contest data as of 2026-11-19 (handle: bindles,
profile https://leetcode.com/u/bindles/ ; numbers pulled via mirror API - LeetCode blocks
direct fetches from this machine).

## Placement

- Contest rating: 1540, max 1641, 12 contests, top ~34.5% - this is the ground truth,
  replacing the diagnostic band. The diagnostic sheet stays as a cross-check when filled.
- Volume: 802 problems solved (471 easy / 278 medium / 53 hard), acceptance rate 81.1%.
- Placed tier: C.
- Contest solve pattern across 12 contests: mostly 2/4, occasional 3/4; three contests at
  1/4 and one at 0/4. Rating peaked at 1641 (June 2024) and slid to 1540 by the last
  contest (Feb 2026). Finish times in the last four contests ran 1673-4637 seconds -
  mediums are not consistently closed fast, and the trend is flat-to-down, not up.
- Two weakest pillars by error mix: to be set by the first error-log entries. Provisional,
  from the contest history only: medium speed/slow finish (T-shaped) and hard reach
  (53 hard solved out of 991 - pattern reach, P-shaped).

### Target rating band (finalized - placement done, Tier C, baseline 1540)

Current LeetCode division boundaries could not be confirmed from sources, so targets are
set by rating band, not division name. Provisional ladder:

| Placed tier | 3-month target band | Championship target |
|-------------|--------------------|---------------------|
| D | 1400-1500 | 1600 by month 4 |
| C | 1500-1700 | 1800 by month 4 |
| B | 1700-2000 | 2100 by month 5 |
| A | 2000-2200 | 2300+ (contender range) |

Once you contest for real, your LeetCode contest rating replaces the diagnostic band as the
ground truth, and the target band becomes your division's championship zone.

## Weekly scoreboard (Sunday review)

| Week | Contests | Solve rate (Easy/Med/Hard) | Avg time (Med) | Wrong submissions | 7d spaced-rep pass | Focus |
|------|----------|----------------------------|----------------|-------------------|--------------------|-------|
| 1 | - | - | - | - | - | P + T (provisional from contest history; overwritten by first error-log entries) |

## Monthly checkpoints

- Month 1: -90% spaced-rep pass on pillars studied; contest solve rate mediums - 60% under 20 min.
- Month 2: binary search-on-answers and DP families - 90%; mediums - 15 min average.
- Month 3: championship simulation - 2h virtual contests weekly, hard solve rate - 50%, wrong-submission average < 0.5.

## Contest history log

Contests go in `contest_log.md` (one parseable line per contest). Run
`scripts/contest_tracker.ps1` each Sunday after the contest day - it computes the
4-contest moving averages and checks them against the tier targets from contest_protocol.md.

(no contests logged yet)

## Notes

The only number that matters long-term is the error-log mix trending toward zero in the top
two categories. Rating is a lagging indicator - the plan optimizes the leading ones.


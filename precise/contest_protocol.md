# Contest Protocol - the weekly 2h virtual contest

Pick any past LeetCode weekly contest (the archive runs weekly; contests are numbered, so
pick a recent one from leetcode's contest archive - do not reuse a contest you have solved
before). 4 problems, typical shape: 1 easy, 2 mediums, 1 hard.

Rules (all non-negotiable):
- 2 hours, single sitting. No pausing, no external resources, no hints.
- Wrong submissions count as penalties: +1 penalty per wrong submission on a problem.
- The easy must be AC'd within 10 minutes or the week logs a T-category error.
- After the contest, before the Sunday review: spend 45 min solving anything you failed,
  then write the postmortem. A failed contest without a postmortem is a wasted contest.

Weekly contest score (record in progress_tracker.md):
- Solved count + total penalty + time-to-first-AC per problem.
- Weekly points = solves, tie-broken by penalty. Track the 4-week moving average -
  single weeks lie, trends do not.

Thresholds by tier (from placement, diagnostic.md):
- Tier A (12-15): target >= 3/4 with <= 1 penalty; hard attempted on every contest.
- Tier B (8-11): target 2/4 with mediums AC'd <= 40 min each.
- Tier C (4-7): target 1-2/4; mediums only, no hard - accuracy over reach.
- Tier D (0-3): do not contest yet; drills only until pillar 1 passes the 90% gate.

Standing rules across weeks:
- The contest's two mediums are chosen from your two error-log top categories whenever the
  archive allows it (e.g., a P-heavy week means picking a contest where a greedy/constructive
  problem appears in the medium slot).
- Any contest problem solved outside contest rules does not count toward the moving average.
- Every third contest: contest day becomes a reconstruction day instead - redo your three
  worst past-contest failures from a blank file, timed.

Sets: for weeks 1-4 use the fixed ladder in contest_sets.md unless the actual archive matches your top two categories better - comparable material makes the first trend trustworthy.

# Contest sets

Primary rule still wins: pick the actual past weekly contest whose medium slots match your
error-log top two categories (contest_protocol.md). Use a set below when the archive does not
line up, or as the fixed ladder for weeks 1-4 so the first trend is measured on comparable
material. Numbers only include problems confirmed live in this session or confidently known.

Tier handling:
- Tier C: drop the hard slot; run three problems and add a 20-minute accuracy check on mediums.
- Tier D: no contests yet; these sets become the pillar-gate drill order instead.

Set 1 (baseline, broad - weeks 1):
1. easy   Two Sum (#1) - pillar 1 warm-up, 10-minute cap applies
2. medium Daily Temperatures (#739) - pillar 3, confirmed medium
3. medium Fruit Into Baskets (#904) - pillar 2, confirmed medium
4. hard   Minimum Window Substring (#76) - pillar 2/1 hybrid, confirmed hard

Set 2 (category rotation demo - week 2, override if error log says otherwise):
1. easy   Single Number (#136) - pillar 8, bit trick or hash
2. medium Longest Substring Without Repeating Characters (#3) - pillar 2
3. medium Koko Eating Bananas (#875) - pillar 4, binary search on the answer
4. hard   Word Break II (#140) - pillar 6, memoized backtracking

Set 3 (week 3, reconstruction day - redo three worst past failures instead; fallback set):
1. easy   Group Anagrams (#49) - pillar 1
2. medium Product of Array Except Self (#238) - pillar 1, no-division constraint
3. medium Subarray Sum Equals K (#560) - pillar 1, prefix-sum + map
4. hard   Palindrome Partitioning II (#132) - pillar 6, partition DP lower bound

Set 4 (week 4, closes the first 4-contest window the tracker averages):
1. easy   Contains Duplicate II (#219) - pillar 1, window + set
2. medium Top K Frequent Elements (#347) - pillar 7
3. medium Daily Temperatures (#739) re-run at speed - pillar 3, must AC under 12 min
4. hard   Distinct Subsequences (#115) - pillar 6, the counting-DP test

Recording: contest_log.md line per session using the protocol format; the set number in the
label column (e.g., "2026-11-20 | set 1 | 3/4 | 1 | 35.0 | note") keeps the tracker parsing.

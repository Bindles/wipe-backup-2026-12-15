# Complexity reference card

Write the constraint-derived target complexity on paper BEFORE coding. If your first correct
algorithm is slower than the target, you must upgrade or flag the gap - that is a category C
error the moment the judge disagrees. These are rules of thumb at roughly 10^8 simple
operations per second; a real time limit scales that budget accordingly.

| Constraint (n) | What the judge accepts | Typical algorithms |
|---|---|---|
| n <= 20 | up to ~10^7 ops | backtracking, bitmask subsets |
| n <= 100 | up to ~10^6-10^8 ops | O(n^2), O(n^3) DP |
| n <= 1000 | ~10^8 ops | O(n^2) |
| n <= 10,000 | ~10^8 ops | O(n log n), O(n sqrt n) |
| n <= 100,000 | ~10^8 ops | O(n log n); O(n) if tight |
| n >= 1,000,000 | O(n) or better | single pass, counting, radix; O(log n) per query |

Memory rule: a typical 256 MB limit means roughly 2.5 x 10^7 integers. A dp table of
n x m must fit this; if it does not, look for a rolling-array DP or a different formulation.

Predicate rule (pillar 4 trigger): when the question asks for a minimum or maximum and
"can we achieve X?" is monotone in X, binary search on the answer is the intended shape -
the complexity then is O(n log range), and "O(n log n)" reads as O(n log range) when the
range is bounded by n.

Query rule: many queries on a small alphabet -> prefix counts per character; offline
queries sorted by threshold -> union-find; online order statistics -> two heaps (pillar 7).

During the 10-minute timed drill and contest day, write this one line before coding:
"n = ..., target = ..., my plan = ...". After the session, any mismatch goes in the
error log as C.

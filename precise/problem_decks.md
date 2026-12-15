# Pattern Decks - the drill ladder (8 pillars x 8 problems)

Rules for drills (the 1h daily block):
- Work each pillar's ladder in order. Entry problems build the reflex; core problems
  force reconstruction from a blank file; application problems are timed.
- Drill targets: mediums in <= 20 min, hards in <= 40 min. Entry problems in <= 10 min.
- Every solved problem goes into the spaced-rep scheduler. The gate is 90% at 7d.
- Learn the TRIGGER PHRASE per pillar first - it is the weapon against category-P errors
  (pattern misidentification). If you can name the trigger before coding, you are
  pattern-reading correctly.
- Problem names are exact LeetCode titles. Numbers only where I am certain; otherwise
  search the exact name. Current difficulty labels vary by archive era - the time targets
  below are what matter, not the official label.

## Pillar 1 - Hashing & prefix sums
Trigger: "count or find pairs/subarrays with property X" -> frequency map or prefix-sum map.
1. Two Sum (#1) - hash map reflex
2. Group Anagrams (#49) - canonical-form key
3. Subarray Sum Equals K (#560) - prefix sum + count map
4. Product of Array Except Self (#238) - prefix/suffix, no division
5. Longest Substring Without Repeating Characters (#3) - set-based window, first application
6. Contains Duplicate II (#219) - map of last positions
7. Fruit Into Baskets (#904) - window + count map, the bridge to pillar 2
8. Longest Nice Substring (#1790) - bit trick + window, cross-pillar

## Pillar 2 - Two pointers & sliding window
Trigger: "contiguous window or sorted-ish array + optimize one measure" -> window or opposite pointers.
1. Container With Most Water (#11) - opposite-direction invariant, prove it on paper
2. Max Consecutive Ones III (#1004) - expand/contract with a budget
3. 3Sum (#15) - sort + dedupe discipline
4. Minimum Window Substring (#76) - expand/contract with counts
5. Trapping Rain Water (#42) - two-pointer contribution argument
6. Sliding Window Median (#480, confirmed live) - window + two-heap maintenance
7. Minimum Size Subarray Sum (#209) - fixed-size vs at-least window decision rule
8. Longest Substring Without Repeating at contest pace (re-run #3, <= 10 min) - reflex lock-in

## Pillar 3 - Monotonic stack & deque
Trigger: "next greater/smaller, or max/min over a moving window" -> monotonic structure.
1. Next Greater Element I (#496) - the smallest monotonic stack form
2. Daily Temperatures (#739) - the canonical version
3. Next Greater Element II (#503) - circular wrap
4. Online Stock Span (#901) - amortized stack, prove O(n)
5. Remove Duplicate Letters (#321) - monotonic + last-occurrence pruning
6. Largest Rectangle in Histogram (#84) - stack over bars, the classic
7. Sliding Window Maximum (#239) - monotonic deque
8. Sum of Subarray Minimums (#907) - contribution via nearest-smaller, modulo discipline

## Pillar 4 - Binary search & binary search on the answer
Trigger: "min or max value where a feasibility predicate flips once" -> search the answer space, not the array.
1. Search in Rotated Sorted Array (#33) - implicit sortedness read
2. Find Minimum in Rotated Sorted Array (#153) - boundary reflex
3. Search a 2D Matrix (#74) - flatten to 1D
4. Koko Eating Bananas (#875) - binary search on the answer, first full version
5. Minimum Speed to Arrive on Time (#1870) - predicate with edge-case discipline
6. Magnetic Force Between Two Balls (exact-name search - number unconfirmed) - max-min feasibility
7. Median of Two Sorted Arrays (#4) - partition-based, the classic proof
8. Split Array Largest Sum (#410) - predicate design + overflow care

## Pillar 5 - Graph traversal & union-find
Trigger: "connections, regions, or ordering with prerequisites" -> graph model or union-find.
1. Flood Fill (#735) - recursion reflex on a grid
2. Number of Islands (#200) - flood fill counting components
3. Number of Provinces (exact-name search, #2007) - union-find first pass, then DFS for contrast
4. Clone Graph (#133) - graph as data structure, visited-set discipline
5. Course Schedule (#207) - cycle detection / topological sort
6. Course Schedule II (#210) - topological order, the constructive twin of #207
7. Min Cost to Connect All Points (#1584) - MST, Prim from scratch
8. Word Ladder (#127) - implicit graph, BFS shortest path

## Pillar 6 - DP families
Triggers, by family: "ways/cost over stages" -> linear DP; "grid paths" -> 2D DP;
"items + capacity" -> knapsack; "best ending at i" -> ending-here DP; "k-th step/modulo state" -> state machine.
1. Climbing Stairs (#70) - linear reflex
2. House Robber (#198) - ending-here DP, family root
3. Decode Ways (#91) - interpretation-dependent transitions (careful)
4. Word Break (#139) - memoized reachability
5. Coin Change (#322) - unbounded knapsack
6. Longest Increasing Subsequence (#300) - O(n^2) first, then the patience O(n log n) version required
7. Edit Distance (#72) - 2D grid DP, reconstruction required
8. Max Profit in Job Scheduling (#1235) - sort + DP + binary search, cross-pillar synthesis

## Pillar 7 - Heap & greedy exchange
Trigger: "always take the current best" -> heap; "prove greedy works" -> exchange argument on paper before code.
1. Top K Frequent Elements (#347) - count + heap or bucket, two solutions
2. Kth Largest Element in an Array (#215) - quickselect or heap
3. K Closest Points (#973, confirmed live) - heap with distance key
4. Reorganize String (#767) - greedy against the constraint, simulate
5. Task Scheduler (#621) - greedy layout + closed-form proof
6. Meeting Rooms II (#253) - min-heap over sorted starts
7. Ugly Number II (#264) - multi-source heap / DP merge
8. Median of Data Stream (#295) - two-heap invariant maintenance

## Pillar 8 - Bit manipulation & math
Trigger: "XOR properties, masks over a small set, primes/divisibility, modular arithmetic."
1. Single Number (#136) - XOR identity reflex
2. Find the Difference (#389) - XOR as multiset difference
3. Count Primes (#204) - sieve to O(n log log n)
4. Total Hamming Distance (#477) - bit-by-bit contribution counting
5. Count the Number of Consistent Strings (#1692, exact-name check) - subset masks
6. Maximum XOR of Two Numbers in an Array (#421) - trie or prefix-mask search
7. Fast exponentiation + modular inverse - drill, not a single problem; implement powmod from scratch twice, with and without Fermat
8. Expected-value basics: any LeetCode probability/expectation problem where a linearity-of-expectations argument applies - prove on paper, then code

## Weekly rotation (once all ladders are underway)
- Odd weeks: pillars 1, 3, 5, 7 (structural patterns).
- Even weeks: pillars 2, 4, 6, 8 (optimization + math).
- The error log overrides the rotation: if category-P entries for a pillar appear 3 weeks
  running, that pillar joins the drill focus regardless of parity.



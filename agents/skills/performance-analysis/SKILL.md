---
name: performance-analysis
description: Find and fix performance problems using measurements, not guesses. Use when something is slow, uses too much memory or CPU, for startup time, latency or throughput questions, or before optimising code.
---

# Performance analysis

## Inputs
- The slow operation, how it is triggered, and the target (e.g. "under 200 ms", "half the memory").

## Workflow
1. **Measure a baseline** with a repeatable command: a benchmark, `hyperfine '<cmd>'`, the test runner's timing, `time`, or the platform profiler (`py-spy`, `go test -bench . -cpuprofile`, `node --cpu-prof`, `nvim --startuptime`). Record numbers.
2. **Profile** to find where time or memory actually goes. Do not optimise code that is not in the top of the profile.
3. **Hypothesise** from the profile: algorithmic complexity, repeated work, N+1 I/O, allocations in hot loops, synchronous I/O, missing caching or indexes, lock contention.
4. **Change one thing** at a time and re-measure under the same conditions. Keep changes that clearly help; revert the rest.
5. **Check correctness**: run the tests after each kept change.

## Output
- Baseline vs after numbers, the command used, and the profile evidence for each change.
- Trade-offs introduced (memory vs speed, complexity, cache invalidation).

## Constraints
- No micro-optimisations without profile evidence. Keep readability unless the gain is significant and measured.

## Done when
The target is met (or the remaining bottleneck is identified and explained) with before/after measurements.

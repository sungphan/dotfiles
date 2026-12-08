---
name: bug-investigation
description: Find the root cause of a bug and fix it with a regression test. Use for errors, crashes, failing tests, wrong output, flaky behaviour or "this used to work" reports.
---

# Bug investigation

## Inputs
- Symptom: error message, stack trace, failing test, logs, steps to reproduce.
- Expected vs actual behaviour.

## Workflow
1. **Reproduce.** Run the failing test or the smallest command that shows the bug. Record the exact output. If you cannot reproduce, say so and list what you tried before guessing.
2. **Collect evidence.** Read the full stack trace, diagnostics and logs. Note the first frame in project code.
3. **Trace the path.** Read the code from that frame backwards to where the bad value or state originates. Use `rg`, LSP references and `git log -S` / `git bisect` (ask before a long bisect) for regressions.
4. **State the root cause** in one sentence with `path:line`. Distinguish it from the symptom. If several causes are plausible, rank them and test the top one.
5. **Write a regression test** that fails for the current code for the right reason.
6. **Fix minimally** at the root cause, not at the symptom site.
7. **Verify after the last relevant edit.** Rerun the original reproduction and the affected tests. Report which commands ran and their results. If a check is blocked, say what remains unverified.
8. **Look for siblings.** Search for the same pattern elsewhere and report (do not silently fix) other occurrences.

## Output
- Root cause (one sentence, `path:line`), the fix, and the regression test name.
- Commands run with results.
- Verdict: **verified** (the reproduction and the regression test were rerun after the last edit and pass), **partial** (fixed in some cases, or a check could not run; say which) or **failed** (the symptom remains). Only verified means fixed.

## Constraints
- No speculative fixes without evidence. No catch-all error swallowing.
- Do not change unrelated behaviour.

## Done when
The regression test failed before the fix, passes after it, and the original symptom is gone.

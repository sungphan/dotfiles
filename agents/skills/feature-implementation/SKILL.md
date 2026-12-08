---
name: feature-implementation
description: Implement a new feature or behaviour change end to end - plan, code, format, lint, test and review. Use when asked to add, build or change functionality in an existing codebase.
---

# Feature implementation

## Inputs
- The requirement, plus acceptance criteria if given. Ask once if the requirement is ambiguous in a way that changes the design; otherwise state your assumption and continue.

## Workflow
1. **Understand.** Restate the requirement in one or two sentences and list acceptance criteria. If it is vague, spans several sessions or needs sign-off, write it up with the `spec` skill first.
2. **Explore.** Use the `codebase-exploration` skill to find the modules, patterns and tests this change touches. Follow existing conventions over your own preferences.
3. **Plan.** Use the implementation-plan skill for work that needs a plan. Record the paths to change, the verification commands and the risks. Proceed within the authorized scope. Ask before materially expanding it or making a consequential choice the user has not made. Compare the final diff, including new files, with the intended scope.
4. **Implement** in small steps. Reuse existing helpers. Preserve unrelated edits. Keep formatting and refactoring within the task scope, and do not add dependencies without asking.
5. **Format and lint** with the project's tools (look in `AGENTS.md`, `package.json`, `Makefile`, `pyproject.toml`, `.pre-commit-config.yaml`).
6. **Test.** Add or update tests for the new behaviour, including one failure/edge case. Run the relevant tests, then the wider suite if it is fast.
7. **Fix failures** by reading the real output. Never weaken or delete a test to make it pass.
8. **Review and verify.** Check that the diff satisfies the acceptance criteria and review it with the `code-review` checklist. Run the applicable verification after the last relevant edit. Report what passed, failed or could not run. When a spec exists, finish with the `spec` skill's converge mode.

## Output
- What changed and why, as a list of `path` → change.
- Verification: the exact commands run and their result (pass/fail counts).
- Anything not done or not verified.

## Constraints
- Stay in scope; note unrelated problems instead of fixing them.
- No commits, pushes or PRs unless asked (see `git-workflow`).
- Never invent test results.

## Done when
Acceptance criteria are met, relevant tests pass and were actually run, and the diff contains no debug code or unrelated edits.

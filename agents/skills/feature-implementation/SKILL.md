---
name: feature-implementation
description: Implement a new feature or behaviour change end to end - plan, code, format, lint, test and review. Use when asked to add, build or change functionality in an existing codebase.
---

# Feature implementation

## Inputs
- The requirement, plus acceptance criteria if given. Ask once if the requirement is ambiguous in a way that changes the design; otherwise state your assumption and continue.

## Workflow
1. **Understand.** Restate the requirement in one or two sentences and list acceptance criteria.
2. **Explore.** Use the `codebase-exploration` skill to find the modules, patterns and tests this change touches. Follow existing conventions over your own preferences.
3. **Plan.** Use the implementation-plan skill for work that needs a plan. Record the paths to change, the verification commands and the risks. For a change touching more than ~3 files or any public API, show the plan and wait for approval before editing. For read-only work, use the agent’s read-only mode when available. For implementation, compare the final diff against the planned paths and surface any necessary scope expansion before editing outside them.
4. **Implement** in small steps. Reuse existing helpers. Preserve unrelated edits. Keep formatting and refactoring within the task scope, and do not add dependencies without asking.
5. **Format and lint** with the project's tools (look in `AGENTS.md`, `package.json`, `Makefile`, `pyproject.toml`, `.pre-commit-config.yaml`).
6. **Test.** Add or update tests for the new behaviour, including one failure/edge case. Run the relevant tests, then the wider suite if it is fast.
7. **Fix failures** by reading the real output. Never weaken or delete a test to make it pass.
8. **Review** your own diff (`git diff`) with the `code-review` checklist.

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

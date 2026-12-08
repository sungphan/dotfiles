---
name: test-driven-development
description: Drive a change with tests first (red, green, refactor). Use when asked to write tests, use TDD, add coverage, or when behaviour must be pinned down before changing code.
---

# Test-driven development

## Inputs
- The behaviour to add or protect. The project's test framework and command (check `AGENTS.md` or the build files).

## Workflow
1. **Find the test conventions.** Locate existing tests for nearby code; copy their structure, naming, fixtures and assertion style.
2. **List cases** before writing code: happy path, boundaries, invalid input, error paths, and any concurrency or ordering cases.
3. **Red.** Write one failing test. Run it and confirm it fails *for the expected reason* (not an import or syntax error).
4. **Green.** Write the minimum code to pass. Run the test.
5. **Refactor** with tests green. Re-run after each step.
6. Repeat for the next case. Run the wider suite at the end.

## Rules
- Test behaviour through public interfaces, not private internals.
- One reason to fail per test; descriptive names that state the expectation.
- No sleeps or real network in unit tests; use fakes and fixtures the project already has.
- Never change an existing test's expectation to make code pass without explaining why the old expectation was wrong.

## Output
- Test cases added (names) and what each proves.
- Red/green evidence: the failing then passing run commands and summaries.

## Done when
Every listed case has a test, each was seen failing then passing, and the full relevant suite passes.

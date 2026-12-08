---
name: code-review
description: Review a diff, branch or pull request and report only real, actionable problems with file and line references. Use when asked to review changes, check a PR, self-review before finishing work, or work through review comments on your own change.
---

# Code review

## Inputs
- What to review: working tree (`git diff`, `git diff --staged`), a branch (`git diff <base>...HEAD`), or a PR (`gh pr diff <n>`).
- The intent of the change (PR description, task), if available.

## Workflow
1. **Get the diff and the intent.** For an uncommitted review, inspect staged changes, unstaged changes and relevant untracked files. Read the full diff, then open surrounding code for every non-trivial hunk; a hunk alone is not enough context.
2. **Check intent, then code quality.** Match the changes against the requested scope and acceptance criteria when available. Check the code in order of severity:
   - Correctness: logic errors, wrong conditions, off-by-one, nil/null handling, unhandled errors, broken invariants.
   - Security: injection, path traversal, secrets in code or logs, missing authz checks, unsafe deserialisation (see `security-review` for depth).
   - Concurrency: races, missing locks/awaits, shared mutable state.
   - API compatibility: changed signatures, schemas, config keys, CLI flags, exported names.
   - Performance: N+1 queries, quadratic loops on unbounded input, blocking I/O on hot paths.
   - Tests: is the new behaviour tested, including a failure case? Do the tests actually assert it?
   - Maintainability: duplication of an existing helper, misleading names, dead code.
3. **Verify each finding** by re-reading the code or running a quick check. Drop anything you cannot support.

## Output
For each finding, most severe first:
- `path:line` — **severity** (blocker / should-fix / nit) — what is wrong, a concrete failure scenario, and the suggested fix.
End with a one-line verdict. If there are no real findings, say so plainly.

## Constraints
- Do not invent issues or pad the list. No style nits the formatter would fix.
- Keep the review read-only. Report unrelated issues separately if they are material. Apply fixes only when implementation is explicitly requested. When asked to fix review findings, recheck them against the current code first because the diff may have changed.

## Responding to review feedback
When you receive review comments on your own change:
1. Read every comment before changing anything. Group duplicates.
2. Verify each against the current code. A comment can be right, wrong, already fixed or out of date.
3. Fix the ones that hold, smallest change first, and rerun the affected checks.
4. Push back on the ones that do not hold, with the evidence (`path:line`, a test or a command output). Ask when a comment is ambiguous instead of guessing.
5. Reply per comment with what changed or why it did not. Do not post replies or resolve threads without the user's go-ahead (see `git-workflow`).

## Done when
Every reported finding has a location, a concrete scenario and was verified against the code.

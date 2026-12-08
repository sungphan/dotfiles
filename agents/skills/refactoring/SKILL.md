---
name: refactoring
description: Restructure code without changing its behaviour, in small verified steps. Use when asked to refactor, clean up, extract, rename, split or simplify code.
---

# Refactoring

## Inputs
- The target code and the goal (readability, duplication, coupling, testability, performance).

## Workflow
1. **Map dependencies.** Find every caller and implementer (LSP references, `rg -n "<name>"`, `ast-grep run -p '<name>($$$)'`). Include dynamic uses: strings, reflection, config, templates.
2. **Pin behaviour.** List the behaviour that must not change. Run the existing tests and record the baseline. If coverage is thin, add characterisation tests first (see `test-driven-development`).
3. **Plan small steps.** Each step must leave the code compiling and tests green: rename, extract, move, inline, then simplify. Show the plan if it spans many files or a public API.
4. **Execute step by step.** Prefer mechanical tools (LSP rename, `ast-grep run -p … -r …` rewrites) over hand edits for repetitive changes. Run the relevant tests after each meaningful step.
5. **Review the final diff** for accidental behaviour changes: altered defaults, error messages, ordering, side effects, public names.

## Constraints
- No behaviour changes mixed into a refactor. Note bugs you find; fix them separately if asked.
- Keep public APIs stable unless the user agreed to change them; if they change, update all callers in the same change.

## Output
- Steps performed, files touched, and test results before and after.

## Done when
Baseline and final test results match, and the diff contains only structural changes.

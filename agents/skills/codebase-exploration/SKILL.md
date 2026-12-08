---
name: codebase-exploration
description: Map an unfamiliar codebase or feature area before changing it. Use when asked how something works, where something lives, what calls what, or before planning any non-trivial change in code you have not read yet.
---

# Codebase exploration

Build an accurate, evidence-backed map of the code relevant to a question. Read before you reason; never describe code you have not opened.

## Inputs
- The question or the area to change (feature, symbol, error message, file).
- Optional: entry points the user already knows.

## Workflow
1. **Orient (2–3 tool calls).** Read `AGENTS.md` / `CLAUDE.md` / `README*` at the repo root. Note the language, build system, test command and layout.
2. **Locate.** Search for the exact names first, then synonyms:
   - `rg -n "<symbol|string>"` for text, `rg --files | rg <pattern>` for files.
   - `ast-grep run -p '<pattern>' -l <lang>` for structural matches (calls, definitions), when installed.
   - LSP (definition, references, document symbols) when available in the editor.
3. **Trace.** From each hit, follow the call path one level up (callers) and one level down (callees) until the behaviour is explained. Stop expanding when a branch is clearly unrelated.
4. **Confirm with tests.** Find the tests that exercise the area (`rg -l "<symbol>" -g '*test*'`). They document intended behaviour.
5. **Check history when intent is unclear.** `git log -L :<function>:<file>` or `git log -S "<string>" --oneline`.

## Output
- A short answer to the question first.
- A map: `path:line` → one-line role, ordered along the call path.
- Open questions and anything you could not verify.

## Constraints
- Read-only. Do not edit files during exploration.
- Prefer targeted reads (ranges) over whole large files.
- Cite `path:line` for every claim.

## Done when
Every claim in the answer points at code you read, and the user could open each cited line to confirm it.

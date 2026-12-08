---
name: code-audit
description: Audit the health of a repository or a named area. Use for broad codebase audits and prioritized improvement lists.
---

# Code audit

1. State the scope and expected users or load. Map entry points, dependencies, configuration and tests. Trace important reads, writes and failure paths.
2. Prioritize reproducible correctness and data-loss issues, then meaningful performance, test and maintenance gaps. Inspect callers before calling code unused. Assess performance against expected load.
3. Report only findings with a path, concrete failure or cost, impact and smallest viable fix. Mark unverified leads separately. State which paths and checks were omitted.
4. Keep the audit read-only. End with what to fix first, or say no actionable issues were found. Implement fixes only in a separately authorized pass.

For a diff, branch or pull request, use the code-review skill.

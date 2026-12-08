---
name: implementation-plan
description: Make a scoped implementation plan when asked to plan first, propose an approach, or get approval before edits.
---

# Implementation plan

1. Read the project instructions, affected code, callers and relevant tests. Check the working tree for edits to preserve.
2. State the intended behavior and how to tell when it works. Resolve routine choices from existing patterns. Ask only about decisions that materially change scope or risk.
3. List the paths or components to touch, the smallest viable change, the checks to run and any unresolved decisions. Name boundaries that matter, such as migrations, public APIs or unrelated working-tree changes.
4. For a plan-only request, stop with the plan. If implementation was authorized, proceed within the agreed scope. Get agreement before expanding into unrelated components or making a consequential change outside the plan.

Use read-only mode when available. During implementation, compare the final diff, including new files, with the plan and explain any agreed deviations. Report checks that actually ran.

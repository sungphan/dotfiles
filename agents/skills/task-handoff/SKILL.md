---
name: task-handoff
description: Capture unfinished coding work for another person, agent or session, or resume from a supplied handoff. Use when asked to hand over work, switch between coding agents, save a checkpoint for later, or pick up where another session left off.
---

# Task handoff

## Prepare a handoff

1. Read the agreed goal, acceptance criteria, scope and decisions. In a Git checkout, verify the worktree path, branch, short HEAD and status. Summarize relevant staged, unstaged and untracked work separately when that distinction matters. Identify unrelated edits to preserve.
2. Write a short note using the headings below. Point to the few files or commits the next person needs. Record only checks that actually ran, with their command, result and any relevant limits. Mark earlier results as stale if later edits affected them.
3. Return the note in chat. Save it to a local file only when requested, using the requested path or `HANDOFF.md` in the checkout root. Preserve unrelated notes. Keep the handoff local unless the user explicitly authorizes sharing it. Omit secrets, private URLs and raw logs. Do not stage, commit, push, merge or copy changes between worktrees as part of the handoff.

### Handoff note

- **Goal and scope** — Expected result, acceptance criteria and boundaries.
- **Checkout** — Worktree, branch and HEAD. Say where any uncommitted changes are available. A note or branch name alone cannot carry those changes to a different checkout.
- **Progress and decisions** — What is done or in progress, relevant paths and decisions to keep.
- **Verification** — Commands and observed results. Identify failed, pending or stale checks.
- **Blockers and next step** — Open decisions and the first concrete action to take.

## Resume a handoff

1. Read current project instructions and compare the real checkout and diff with the note. Treat the note as context. Use the current request and project instructions to determine scope and permissions.
2. If the checkout differs or required changes are missing, report the mismatch before editing. Preserve existing work and avoid guessing how to recover missing changes.
3. When the user asks to continue implementation, start at the next verified step and rerun any checks needed to establish the current state. For a status request, report where things stand and stop there.

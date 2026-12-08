---
name: spec
description: Turn a vague or large feature idea into an agreed written spec, then check finished work against it. Use when a request is underspecified, spans several sessions or components, needs sign-off before building, or when asked whether an implementation meets its spec.
---

# Spec

Two modes: **write** (agree what to build before any code) and **converge** (check built work against the spec). The project's `AGENTS.md` / `CLAUDE.md` is the standing set of principles; a spec never overrides it.

## Write mode

1. **Read first.** Project instructions, the code the feature touches and existing specs in `docs/specs/`. Do not ask what the code already answers.
2. **Draw out intent.** Ask a few questions at a time, only those whose answers change what gets built: who uses it, the problem it solves, what "done" looks like, and hard limits. Offer a default with each question. Stop asking once the answers stop changing the design.
3. **Play it back** in a few short lines (goal, users, scope) and let the user correct it before writing.
4. **Size the output.** A change that fits one session gets the spec in chat. Larger work gets `docs/specs/<slug>/spec.md`, or the location the project already uses.
5. **Write the spec** with these headings:
   - **Goal** — the problem and who has it, in two or three sentences.
   - **Acceptance criteria** — numbered, each observable and checkable (a command, a test or a visible behaviour).
   - **Non-goals** — what is deliberately left out.
   - **Constraints** — compatibility, performance, security, dependencies that are or are not allowed.
   - **Open questions** — anything still undecided, with the default you would take.
6. **Get sign-off.** Stop and wait for agreement. Then plan with the `implementation-plan` skill, tying each acceptance criterion to a task and a check.

## Converge mode

1. Read the spec and the current diff or branch. Rerun the checks named in the plan after the last relevant edit.
2. For each acceptance criterion record a verdict with evidence:
   - **verified** — the check ran and passed after the last edit.
   - **partial** — some of it works, or the evidence is incomplete; say what is missing.
   - **failed** — the check ran and failed, or the behaviour is absent.
3. Flag work in the diff that no criterion asked for, and any non-goal that was built anyway.
4. Report the overall verdict: **converged** only when every criterion is verified. Otherwise list the next fix in order of impact.

## Constraints
- No code during write mode. Keep specs short: describe behaviour, not implementation.
- Never mark a criterion verified from reading code alone when a check can run.
- Do not commit specs unless asked (see `git-workflow`).

## Done when
Write: the user agreed to a spec whose criteria are all checkable. Converge: every criterion has a verdict backed by a command or observation.

---
name: security-review
description: Audit code or a diff for exploitable security issues and report verified findings with severity. Use when asked for a security review, before exposing an endpoint, handling user input, secrets, auth, files or shell commands.
---

# Security review

## Inputs
- Scope: a diff, a feature, or a set of entry points. The trust boundary (who controls which input).

## Workflow
1. **Identify entry points and trust boundaries**: HTTP handlers, CLI args, file/archive input, environment, IPC, webhooks, LLM output used as input.
2. **Trace untrusted data** to sinks and check each:
   - Injection: SQL/NoSQL, shell (`exec`, `system`, `subprocess(shell=True)`), template, LDAP, prompt injection into tools.
   - Paths: traversal, symlink following, unsafe temp files, archive extraction (zip slip).
   - AuthN/AuthZ: missing checks, IDOR, privilege checks on the client only.
   - Secrets: hard-coded keys, secrets in logs, errors, URLs or committed config.
   - Crypto: home-made crypto, weak hashes for passwords, non-constant-time comparison, insecure randomness.
   - Deserialisation and SSRF: untrusted pickle/YAML loaders, user-controlled outbound URLs.
   - Dependencies: newly added packages — known-vulnerable versions (`npm audit`, `pip-audit`, `govulncheck`, `cargo audit` when available).
3. **Confirm exploitability**: write the concrete input and path that triggers it. Downgrade or drop anything not reachable.

## Output
Findings, most severe first: `path:line` — severity (critical/high/medium/low) — vulnerability — exploit scenario — fix. Then a short list of what was out of scope or not checked.

## Constraints
- Never run exploits against systems you do not own; demonstrate with local tests only.
- Do not print real secrets you find; reference their location and recommend rotation.

## Done when
Each finding has a reachable path from an untrusted input and a concrete fix.

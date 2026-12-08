---
name: documentation
description: Research official library documentation, or write and update project documentation that matches the code. Use when asked how to use a library or API version, to cite docs, or to write a README, docstrings, guides or changelog entries.
---

# Documentation

Two modes: **research** (learn from external docs) and **write** (document this project).

## Research mode
1. **Pin the exact library and version** from the lockfile or manifest (`package-lock.json`, `go.mod`, `uv.lock`, `Cargo.lock`, `lazy-lock.json`).
2. **Search official sources first**: Context7 MCP (`resolve-library-id`, then `query-docs`) when available, then the project's official docs site, release notes and repository README. Avoid blog posts when official docs exist.
3. **Compare with the installed source** when docs and behaviour may differ (read the code in `node_modules`, the module cache, or the plugin directory).
4. **Recommend**: a concise answer with a minimal working example for the pinned version.
5. **Cite** every source with its URL, and note the version it applies to.

## Write mode
1. Read the code being documented; never document behaviour you did not verify.
2. Match the existing doc style, language and location (README sections, docstring format, `docs/`).
3. Cover purpose, usage example, inputs/outputs, errors and side effects; keep it short.
4. Verify commands and code samples by running them when it is safe to do so.

## Constraints
- No invented APIs or options. If something is unverified, say so.
- Keep docs next to the thing they describe; update existing text instead of adding duplicates.

## Done when
Research answers cite official sources for the pinned version; written docs match current code and their examples run.

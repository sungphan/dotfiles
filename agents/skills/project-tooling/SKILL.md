---
name: project-tooling
description: Use by default when writing, editing or testing JavaScript, TypeScript, Node.js or Python code, including frameworks. Also use for Go module setup, dependency management, runtime pins and CI.
---

# Project tooling

Follow explicit requests first. Check repository instructions and CI, then
the owning workspace root, manifests, version files and lockfiles. For nested
packages use the workspace manager and lockfile. Preserve existing npm, Yarn,
Bun, Poetry, pip or other workflows. If signals conflict (e.g. a pnpm pin
beside package-lock.json), check CI and history. If still ambiguous, ask before
installing, migrating or rewriting lockfiles. Apply defaults only where the repo
has no established choice. Keep project setup local to the repo.
For ordinary code edits, use the existing environment to run checks. Do not
initialize a project, change version pins or add dependencies just to apply this skill.

## Node.js, JavaScript and TypeScript

- For new projects use mise and pnpm. Pick a supported Node LTS compatible with
  the framework and a compatible pnpm release. Prefer installed compatible versions.
  In the project root run `mise use --pin node@<version> pnpm@<version>`.
  Check `mise exec -- node -v` and `mise exec -- pnpm -v`. Use `mise exec --`
  before commands when shell activation is missing.
- For a plain package with pnpm 12, run `pnpm init -y --no-init-package-manager`.
  Set `pnpm pkg set packageManager=pnpm@<exact-version>` to match mise.
  The default init can select a newer release.
- For frameworks use their official pnpm generator, e.g. `pnpm create vite my-app`.
  Scaffold once into an empty target. Prefer skipping auto-install when supported.
  Run the generator with the selected tools, then pin in the generated root.
  Keep an existing compatible packageManager or devEngines pin consistent.
- Use `pnpm install`, `pnpm add`, `pnpm add -D`, `pnpm remove`, `pnpm run`
  and `pnpm exec` for local tools. Reserve `pnpm dlx <tool>@<version>` for
  trusted one-offs. Target workspace packages with `pnpm --filter <name> add ...`.
- Track mise.toml, package.json and pnpm-lock.yaml. Verify a clean install with
  `pnpm install --frozen-lockfile` in CI, then run the project's actual checks.

## Python

- Use uv for both Python and packages. Pick a compatible minor, e.g. 3.13.
  Use `uv init --python 3.13` for an app, add `--lib` for a library or
  `--no-package` for a simple script project. For one standalone script use
  `uv init --script demo.py` and `uv add --script demo.py <dependency>`.
- Use `uv python install 3.13` if needed. Pin the selected interpreter with
  `uv python pin <major.minor.patch>` for reproducible app environments.
  Keep requires-python as the supported range, especially for libraries.
- Use `uv add`, `uv add --dev`, `uv remove` and `uv sync`. Track pyproject.toml,
  uv.lock and the project .python-version. Exclude .venv. Run the entry point
  defined in pyproject.toml or the generated script with `uv run`.
- Use `uv run` for tests and tools that import the project. Use `uvx <tool>@<version>`
  for isolated one-offs. Keep recurring tools in dev dependencies.
  In CI run `uv sync --locked` and `uv run --locked <check>`.

## Go

For a new personal module with a bare repo name, use
`go mod init github.com/sungphan/<repo>` explicitly in scripts and agent shells.
Honor a supplied module path or existing repository remote. Check for go.mod
and go.work first. After adding imports run `go mod tidy`, review go.mod and
go.sum, then run `go vet ./...` and `go test ./...` from the module root.

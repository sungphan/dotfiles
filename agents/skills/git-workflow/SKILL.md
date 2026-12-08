---
name: git-workflow
description: Inspect, stage, commit, branch and prepare pull requests safely with git and the gh CLI. Use when asked to commit, write a commit message, create a branch, summarise changes, or open or update a PR.
---

# Git workflow

## Inputs
- What the user asked for: a message, a commit, a branch, or a PR. Base branch if not the default.

## Workflow
1. **Inspect** before acting: `git status`, `git diff`, `git diff --staged`, `git log --oneline -10`. Identify unrelated or generated files. Check effective author and committer with `git var GIT_AUTHOR_IDENT` and `git var GIT_COMMITTER_IDENT`. Follow the repository’s identity policy.
2. **Commit message**: Conventional Commits (`type(scope): subject`), subject in the imperative under 72 characters, body explaining *why* when it is not obvious. Match the repository's recent log style if it differs. Do not add AI co-author trailers, signatures, generation footers or watermarks. Preserve legitimate human attribution.
3. **Stage precisely**: add the intended paths only (`git add <paths>`), never blindly `git add -A` when unrelated changes exist. Run `git diff --cached --check`, review the staged patch, and report relevant test results before committing. Preserve legitimate human attribution and follow the repository’s commit message policy.
4. **Branch** when on the default branch and a PR is wanted: `git switch -c <type>/<short-topic>`.
5. **PR** with `gh pr create`: title from the main commit, body with summary, testing done, and risks. Use `gh pr view`/`gh pr checks` to report status.

## Safety rules (mandatory)
- **Ask before** committing, pushing, creating, updating or merging a PR, merging branches, or posting comments - unless the user explicitly asked for that action in this request.
- Never run destructive commands without explicit approval: `git reset --hard`, `git clean -fd`, `git push --force`, `git branch -D`, rebasing published branches, `git checkout -- <file>` on uncommitted work.
- Never commit secrets (`.env`, credentials, tokens, `*.local.*` settings); warn if they are staged.
- Do not skip hooks (`--no-verify`) unless asked.

## Output
- The commands you ran and their results; for proposals, the exact message or PR text.

## Done when
The requested git state exists (or the message/PR text is ready), nothing unrelated was staged, and no unapproved externally visible action was taken.

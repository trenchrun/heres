# Step 4: Publish the public repo

## Goal

`main`'s history goes to a new public repo `<handle>/kleio`, with the personal email in commit metadata replaced by the GitHub no-reply address. A fresh clone becomes the local working copy. The private `gitview` repo stays private and unchanged, as the archive.

**Run attended, on `main`, not through `scripts/run_plan.sh`.** The user confirms each outward action just before it runs: creating the repo, pushing, editing repo settings.

**Before starting:**
- Steps 1–3 have merged into `main`.
- No worktree or branch holds unmerged work, and the working tree is clean.
- The identity choice is settled: credited or pseudonymous.
- The user has turned on GitHub's "Keep my email addresses private". Optionally, "Block command line pushes that expose my email" too.

## Files affected

None in the repository. This step fills the public repo `<handle>/kleio` and creates the local clone `~/Projects/kleio`.

## Change surface

**Values:**
- `<handle>` from `gh api user -q .login`, `<id>` from `gh api user -q .id`.
- The no-reply address `<id>+<handle>@users.noreply.github.com`. The ID-based form stays linked to the account through handle changes.
- The personal addresses to replace: every author and committer email in `git log --format='%ae%n%ce' main` except GitHub's `noreply@github.com`.

**Rewrite,** on a scratch clone only, never in the working repo:
1. Clone only `main`, with no tags, into the scratchpad: `git clone --no-local --single-branch --branch main`. If the repo has tags, the user decides whether any are published.
2. Rewrite with `git filter-branch --env-filter`. It ships with git, so no new tool is needed. Set `FILTER_BRANCH_SQUELCH_WARNING=1`.
   - When `GIT_AUTHOR_EMAIL` or `GIT_COMMITTER_EMAIL` is a personal address, it becomes the no-reply address.
   - With a pseudonymous identity, `GIT_AUTHOR_NAME` and `GIT_COMMITTER_NAME` also become `<handle>`.
   - Nothing else changes: not messages, trees or trailers.

**Audit.** Every check passes before anything is pushed:
- The rewritten `main` has as many commits as the source `main`. `git log --format=%T` lists the same trees in the same order.
- The `%ae`, `%ce`, `%an` and `%cn` values hold only the no-reply address, `noreply@github.com` and the chosen name.
- No personal address appears in any commit message (`git log --format=%B`). None appears in any file in any commit (`git grep -i -F <address> $(git rev-list main)`).
- No secrets appear in history: search for `ghp_`, `github_pat_`, `sk-`, `AKIA` and `PRIVATE KEY`.
- The list of every path ever committed holds nothing unexpected: `git log --format= --name-only main | sort -u`. In particular, ignored local files such as `.claude/settings.local.json`, `web/dev-fixtures/` and `build/` never appear.

**Publish.** The user confirms each item:
- `<handle>/kleio` already exists, public and empty, created by the user. Check it's still empty (`gh repo view --json isEmpty`). If it has gained a README or license, ask before overwriting.
- Push the rewritten `main` to it.
- `gh repo edit` sets the description "A read-only history viewer for Git on macOS" and the topics `git`, `macos`, `swift`, `developer-tools` and `claude-code`.

**Local working copy:**
- Clone `<handle>/kleio` to `~/Projects/kleio`.
- Copy over the untracked local files the developer uses: `.claude/settings.local.json`, and `web/dev-fixtures/` if present.
- Set the clone's own `user.email` to the no-reply address: `git config` without `--global`, approved with this step. Suggest the user change the global setting themselves.
- `~/Projects/gitview` keeps the private repo as `origin` and stays as it is.
- Claude Code treats the new folder as a new project, so its per-project settings start fresh.

## Verification

- Every audit check above passes. Paste their outputs into the step's report.
- The public repo page shows:
  - the README with the wordmark, switching between light and dark;
  - the screenshots;
  - the license detected as MIT;
  - the Sponsor button.
- In `~/Projects/kleio`:
  - `git log -1 --format=%T` equals the source `main`'s.
  - `swift test`, `node --test 'web/test/**/*.test.js'` and `scripts/build.sh release` pass.
- The private repo is unchanged: its `main` and its pull request still point at the original commits.

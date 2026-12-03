# Step 1: Publish the public repo

## Goal

The screenshots and README describe what `main` does now. Then `main`'s history goes to a new public repo `trenchrun/heres`, with the personal email in commit metadata replaced by the GitHub no-reply address. A fresh clone becomes the local working copy. The private `gitview` repo stays private and unchanged, as the archive.

**Run attended, on `main`, not through `scripts/run_plan.sh`.** The user confirms each outward action just before it runs: creating the repo, pushing, editing repo settings.

**Before starting:**
- `rebrand` has merged into `main`.
- No worktree or branch holds unmerged work, and the working tree is clean.
- The identity is the one `rebrand` step 3 used for the LICENSE: credited or pseudonymous.
- The user has checked USPTO and EUIPO directly for a live mark on "Heres" in classes 9 and 42.
- The user has turned on GitHub's "Keep my email addresses private". Optionally, "Block command line pushes that expose my email" too.

## Files affected

- `README.md`, `branding/screenshots/light.png`, `branding/screenshots/dark.png`: refreshed, when `main` has gained features since `rebrand` merged.

This step also fills the public repo `trenchrun/heres` and creates the local clone `~/Projects/heres`.

## Change surface

**Refresh,** committed to `main` before the rewrite. It applies when `main` has gained features since `rebrand` merged:
- Capture both screenshots again as `feature-plans/rebrand/step3.md` describes, launching the app (asked first).
- In the README, "What it does" covers every feature `main` has, and Usage covers every CLI subcommand and option, the skills and the Settings window.
- The user reviews the screenshots and the README diff before the commit.

**Values:**
- `<id>` from `gh api user -q .id`.
- The no-reply address `<id>+trenchrun@users.noreply.github.com`. The ID-based form stays linked to the account through handle changes.
- The personal addresses to replace: every author and committer email in `git log --format='%ae%n%ce' main` except GitHub's `noreply@github.com`.

**Rewrite,** on a scratch clone only, never in the working repo:
1. Clone only `main`, with no tags, into the scratchpad: `git clone --no-local --single-branch --branch main`. If the repo has tags, the user decides whether any are published.
2. Rewrite with `git filter-branch --env-filter`. It ships with git, so no new tool is needed. Set `FILTER_BRANCH_SQUELCH_WARNING=1`.
   - When `GIT_AUTHOR_EMAIL` or `GIT_COMMITTER_EMAIL` is a personal address, it becomes the no-reply address.
   - With a pseudonymous identity, `GIT_AUTHOR_NAME` and `GIT_COMMITTER_NAME` also become `trenchrun`.
   - Nothing else changes: not messages, trees or trailers.

**Audit.** Every check passes before anything is pushed:
- The rewritten `main` has as many commits as the source `main`. `git log --format=%T` lists the same trees in the same order.
- The `%ae`, `%ce`, `%an` and `%cn` values hold only the no-reply address, `noreply@github.com` and the chosen name.
- No personal address appears in any commit message (`git log --format=%B`). None appears in any file in any commit (`git grep -i -F <address> $(git rev-list main)`).
- No secrets appear in history: search for `ghp_`, `github_pat_`, `sk-`, `AKIA` and `PRIVATE KEY`.
- The list of every path ever committed holds nothing unexpected: `git log --format= --name-only main | sort -u`. In particular, ignored local files such as `.claude/settings.local.json`, `web/dev-fixtures/` and `build/` never appear.

**Publish.** The user confirms each item:
- `trenchrun/heres` already exists, public and empty, created by the user. Check it's still empty (`gh repo view --json isEmpty`). If it has gained a README or license, ask before overwriting.
- Push the rewritten `main` to it.
- `gh repo edit` sets the description "A history viewer for Git on macOS" and the topics `git`, `macos`, `swift`, `developer-tools` and `claude-code`.

**Local working copy:**
- Clone `trenchrun/heres` to `~/Projects/heres`.
- Copy over the untracked local files the developer uses: `.claude/settings.local.json`, and `web/dev-fixtures/` if present.
- Set the clone's own `user.email` to the no-reply address: `git config` without `--global`, approved with this step. Suggest the user change the global setting themselves.
- `~/Projects/gitview` keeps the private repo as `origin` and stays as it is.
- Claude Code treats the new folder as a new project, so its per-project settings start fresh.

## Verification

- When the refresh applied, the user approved the screenshots and the README diff.
- Every audit check above passes. Paste their outputs into the step's report.
- The public repo page shows:
  - the README with the wordmark, switching between light and dark;
  - the screenshots;
  - the license detected as MIT;
  - the Sponsor button.
- In `~/Projects/heres`:
  - `git log -1 --format=%T` equals the source `main`'s.
  - `swift test`, `node --test 'web/test/**/*.test.js'` and `scripts/build.sh release` pass.
- The private repo is unchanged: its `main` and its pull request still point at the original commits.

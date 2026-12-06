# Step 3: Publish the public repo

## Goal

`main`'s history goes to the new public repo `trenchrun/heres`. Commit metadata carries the GitHub no-reply address instead of the personal email, and no commit subject links to a pull request number that the new repo would misread. The repo is set up so that every change, the maintainer's included, goes through a pull request with green CI. A fresh clone becomes the local working copy. The private `gitview` repo stays private and unchanged, as the archive.

**Run attended, not through `run-plan`.** The user confirms each outward action just before it runs: pushing, and each settings change.

**Before starting:**
- Steps 1 and 2 have merged into `main`. No worktree or branch holds unmerged work, and the working tree is clean.
- The user has checked USPTO and EUIPO directly for a live mark on "Heres" in classes 9 and 42.
- The user has turned on GitHub's "Keep my email addresses private". Optionally, "Block command line pushes that expose my email" too.
- `trenchrun/heres` exists, public and empty, created by the user.
- `claude-tools` is public, or step 1's `CLAUDE.md` names it without a link.

## Files affected

None in the repo. This step fills `trenchrun/heres`, configures it, and creates the local clone `~/Projects/heres`.

## Change surface

**Values:**
- `<id>` from `gh api user -q .id`.
- The no-reply address `<id>+trenchrun@users.noreply.github.com`. The ID-based form stays linked to the account through handle changes.
- The personal addresses to replace: every author and committer email in `git log --format='%ae%n%ce' main` except GitHub's `noreply@github.com`.

**Rewrite,** on a scratch clone only, never in the working repo:
1. Clone only `main`, with no tags, into the scratchpad: `git clone --no-local --single-branch --branch main`. If the repo has tags, the user decides whether any are published.
2. Rewrite with `git filter-branch`. It ships with git, so no new tool is needed. Set `FILTER_BRANCH_SQUELCH_WARNING=1`.
   - `--env-filter`: when `GIT_AUTHOR_EMAIL` or `GIT_COMMITTER_EMAIL` is a personal address, it becomes the no-reply address. Names stay: the identity is credited.
   - `--msg-filter`: `sed -E '1s/ \(#[0-9]+\)$//'` drops a trailing pull request number from the subject line only.
   - Nothing else changes: not trees, bodies or trailers.

**Audit.** Every check passes before anything is pushed:
- The rewritten `main` has as many commits as the source `main`. `git log --format=%T` lists the same trees in the same order.
- The `%ae` and `%ce` values hold only the no-reply address and `noreply@github.com`.
- `git log --format=%s` matches no ` (#[0-9]+)$`. `git log --format=%B | grep -nE '#[0-9]+'` lists every remaining number reference for the user to review.
- No personal address appears in any commit message (`git log --format=%B`). None appears in any file in any commit (`git grep -i -F <address> $(git rev-list main)`).
- No secrets appear in history: search for `ghp_`, `github_pat_`, `sk-`, `AKIA` and `PRIVATE KEY`.
- No other private repo of the user's is named in any file or commit message, beyond the mentions the user chose to keep: one repo, in `feature-plans/log-viewer/` (`summary.md`, `step3.md`, `step5.md`, `step8.md`) and in the messages of "Add the run-plan skill and its unattended plan runner", "Step 3: Bridge, fixtures and mock mode" and "Step 8: App integration".
  - The names come from `gh repo list trenchrun --visibility private --limit 100 --json name --jq '.[].name'`, without `gitview`, this repo's old name. They are never written into this plan, the report or the repo.
  - Each name is searched with `git grep -I -i -w -F <name> $(git rev-list main)` and `git log --format=%B main | grep -i -w -F <name>`. The report gives the number of hits outside the kept mentions, not the names; any such hit is shown to the user before the push.
- The list of every path ever committed holds nothing unexpected: `git log --format= --name-only main | sort -u`. In particular, ignored local files such as `.claude/settings.local.json`, `web/dev-fixtures/` and `build/` never appear.

**Publish:**
- Check `trenchrun/heres` is still empty (`gh repo view --json isEmpty`). If it has gained a README or license, ask before overwriting.
- Push the rewritten `main`. Wait for `CI` to pass on it: the ruleset needs the `test` check to have run once.

**Repo settings,** with `gh repo edit` and `gh api`:
- **About:**
  - description "A lightweight Git client for macOS";
  - topics `git`, `git-client`, `macos`, `swift`, `developer-tools`, `claude-code`, `mcp`.
- **Features:** Issues on; Wiki, Projects and Discussions off.
- **Merging:**
  - squash only, with the pull request title as the commit subject and its description as the body;
  - delete branches on merge;
  - "Always suggest updating pull request branches" on.
- **Security:**
  - private vulnerability reporting on;
  - Dependabot alerts on;
  - secret scanning and push protection on.
- **Actions:**
  - the default workflow token read-only;
  - Actions may not create or approve pull requests;
  - workflow runs from pull requests of all outside collaborators need approval.
- **Labels:** GitHub's defaults, plus `needs-repro` and `agent-integration`.

**Ruleset `main`,** created through `gh api repos/trenchrun/heres/rulesets`, targeting the default branch, enforcement active, with no bypass actors:
- `deletion` and `non_fast_forward`;
- `required_linear_history`;
- `pull_request`:
  - 0 required approvals;
  - `allowed_merge_methods: ["squash"]`;
  - review threads must be resolved;
- `required_status_checks`: `test`, from the GitHub Actions app, not strict.

**Local working copy:**
- Clone `trenchrun/heres` to `~/Projects/heres`.
- Copy over the untracked local files the developer uses: `.claude/settings.local.json`, and `web/dev-fixtures/` if present.
- Set the clone's own `user.email` to the no-reply address: `git config` without `--global`, approved with this step. Suggest the user change the global setting themselves.
- `~/Projects/gitview` keeps the private repo as `origin` and stays as it is.
- Claude Code treats the new folder as a new project, so its per-project settings and memory start fresh.

## Verification

- Every audit check above passes. Paste their outputs into the step's report.
- `CI` passed on the pushed `main`.
- The public repo page shows:
  - the README with the wordmark and screenshots, switching between light and dark;
  - the license detected as MIT;
  - the Sponsor button;
  - Contributing, Code of conduct and Security policy in the sidebar;
  - all three forms and both contact links in the issue chooser.
- The ruleset works:
  - a direct push to `main` from the clone is rejected;
  - a test pull request that changes one doc can't merge until `test` passes, then squash-merges without an approval.

  The user confirms the test pull request first. A one-line README fix is enough.
- `/plugin marketplace add trenchrun/heres` in Claude Code lists the `heres` plugin.
- In `~/Projects/heres`:
  - `git log -1 --format=%T` equals the source `main`'s, or the test pull request's parent's does.
  - `swift test`, `node --test 'web/test/**/*.test.js'` and `scripts/build.sh release` pass.
- The private repo is unchanged: its `main` and its pull requests still point at the original commits.

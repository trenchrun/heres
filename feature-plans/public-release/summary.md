# Public release — plan summary

## Goal

Publish Heres free and open source (MIT) as a public GitHub repo, `trenchrun/heres`, that reads like a product. Its README is a short product page and the reference lives in `docs/`. Every change goes through a pull request gated by CI. Contributors find written rules for issues, pull requests, security reports and conduct. A version tag ships a release that installs from a personal Homebrew tap and needs no Apple Developer account and no Xcode.

Runs after `agent-plugin` has merged: the plugin, its marketplace and the README's plugin section are part of what gets published. The GitHub handle is `trenchrun`, and the identity is the one in the LICENSE: credited.

## Scope

- **Product README and `docs/`:**
  - The README becomes a product page: wordmark, pitch, hero screenshot, features with three feature screenshots, install, quick start, Claude Code, privacy, links into `docs/`, sponsor and license.
  - Everything else moves to `docs/`: the CLI, the Claude Code plugin and hooks, the MCP server, agent commits, Settings, install and development.
  - New screenshots in light and dark.
- **Plans stay public as design records:** `feature-plans/README.md` says what the plans are and that the code and `docs/` describe the current state. The backlog was deleted with this revision of the plan.
- **CI and contributor files:**
  - A CI workflow on pushes and pull requests to `main`, and Dependabot for GitHub Actions only.
  - Contributor files: `CONTRIBUTING.md`, `CODE_OF_CONDUCT.md`, `SECURITY.md`, issue forms, a pull request template and `CODEOWNERS`.
- **Publishing:**
  - `main`'s history goes to the fresh public repo. Author and committer emails are rewritten to the GitHub no-reply address, and the `(#N)` suffixes, which would point at the new repo's own issues, are dropped from commit subjects.
  - The repo's settings: merge, security, Actions, labels, and a ruleset that sends every change, the maintainer's included, through a pull request with green CI.
- **Release and Homebrew:**
  - A packaging script and a tag-triggered release workflow.
  - Release notes generated from pull request labels.
  - A tap `trenchrun/homebrew-tap` with the formula `heres`.
  - The install docs and the first release.

## Out of scope

- **Signing and distribution channels:** the Mac App Store, Developer ID signing, notarization, paid tiers and license keys.
- **Platforms:** Intel builds. Homebrew 7 moved Intel macOS to Tier 3, with removal on 2027-09-01.
- **Other Homebrew routes:**
  - A cask: casks are quarantined and fail Gatekeeper without notarization.
  - homebrew-core: it requires source builds and notability.
- **Extras:** a website, a demo GIF or video, a GitHub social preview image, in-app update checks (`brew upgrade` covers updates), and a `CHANGELOG.md` (the release notes are the changelog).
- **`claude-tools`:** publishing it is the user's own task, with its own audit. This plan only links it.
- **Other maintainers, triage roles, a CLA or DCO.**

## Approach

1. **Content lands before publishing.** Steps 1 and 2 merge into the private repo's `main` through pull requests, so the public repo starts complete. Step 2's own pull request runs the new CI once in the private repo.
2. **Keep the plans and the history.** The plans record why the code is the way it is, which contributors and their agents will ask. Publishing them keeps history whole, needs no second repo, and keeps `run-plan` working as it is.
3. **Publish rewritten history to a new repo rather than flipping the private one.** GitHub keeps pull request #1's original commits reachable, so a rewrite pushed to the existing repo would still expose the Gmail address.
   - The rewrite runs on a scratch clone. It changes email fields and drops a trailing `(#N)` from subjects, nothing else.
   - Every rewritten commit keeps its tree.
4. **One maintainer, every change through a pull request.**
   - The ruleset requires the CI check and squash merges. It requires no approvals: GitHub doesn't let authors approve their own pull requests, so a required approval would block the maintainer. Outside pull requests can't merge without the maintainer anyway.
   - There is no bypass.
5. **Install through a formula, not a cask.**
   - Homebrew doesn't quarantine what a formula installs, so the ad-hoc-signed app opens normally.
   - The formula downloads the release archive, so users need no build tools.
   - `--HEAD` builds from source with Command Line Tools 16 or later.

## Dependencies

Before step 1, confirm these versions are still current; the open questions say what changes if not.

- **Runtime:** none new.
- **Build:**
  - Xcode 16.4 (Swift 6.1) locally and in CI.
  - CLT 16 or later for `--HEAD` builds.
- **CI:**
  - GitHub-hosted `macos-15` runner with Xcode 16.4.
  - The current major versions of `actions/checkout` and `actions/setup-node`, pinned to commit SHAs.
  - Node 24 for the web tests.
  - The preinstalled `gh` to create the release.
- **Users:** Homebrew 7.x on Apple Silicon with macOS 14 or later.
- **Accounts the user sets up:**
  - The public repos `heres` and `homebrew-tap`.
  - GitHub's "Keep my email addresses private" setting.
  - A contact address for conduct reports.
- **Authorization:** approving this plan approves the `CLAUDE.md` edits its steps list.

## Open questions and defaults

| Question | Default | What would change it |
|---|---|---|
| Trademark on "Heres" | `rebrand`'s aggregator check found no live mark in software classes. The user checks USPTO and EUIPO directly before step 3 | A registered mark in software classes (9, 42): rename before publishing |
| `claude-tools` | Public at `github.com/trenchrun/claude-tools` before step 3. `CLAUDE.md` links it and says its skills are optional for contributors | Still private: `CLAUDE.md` names the skills as the maintainer's own, without a link |
| Conduct reports | A dedicated address the user gives before step 2, named in `CODE_OF_CONDUCT.md` | No address: reports go to GitHub's "Report content" |
| Questions and ideas | GitHub Discussions off; the issue chooser offers a question form | Steady question traffic: turn on Discussions and send questions there |
| `Claude-Session` trailers in history | Kept: they link to sessions only their owner can open | The user wants them gone: step 3's message filter also drops them |
| First public version | `CFBundleShortVersionString` when step 4 runs (0.1.0 today), tagged `v<version>` | — |
| Tap updates | Manual: the release notes give the url and sha256 for the formula | Frequent releases: a workflow job with a fine-grained token pushes the bump |
| CI runner | `macos-15` with Xcode 16.4 | The project moving to Xcode 26, or the image's retirement: `macos-26` |
| The private `gitview` repo after publishing | Archived on GitHub (read-only) once step 4 is done, kept private | Keeping it writable |
| Local working copy after publishing | A fresh clone at `~/Projects/heres`. The old folder keeps the private repo as its remote | Keeping the old folder: re-point its remotes and reset `main` to the rewritten history |

## Risk and rollback

- **What the app writes:** unchanged. No step changes what Heres reads or writes in a repo, its settings or its session records. The history rewrite runs on a scratch clone, never on the working repo.
- **Moving content to `docs/`:** the CLI's usage text, the Settings page, `install.sh` and two READMEs point at README sections. Step 1 repoints them, and the tests that read the README read `docs/` instead.
- **Publishing can't be undone:**
  - Public content can be forked or cached, so the audits run before the push: no Gmail address in commit metadata, messages or files, no secrets, no unexpected paths, and no private repo named beyond the `log-viewer` mentions the user chose to keep. The plans were checked when this plan was written: no email address, and the author's name only where the LICENSE also has it.
  - The identity is fixed by the LICENSE in history: the rewrite changes metadata and subjects only, never files.
  - Rollback is limited to making the repo private or deleting it.
- **CI:**
  - Pull requests from forks run with a read-only token. First-time contributors' runs wait for the maintainer's approval.
  - Step 2's pull request spends private-repo macOS minutes once. The public repo's minutes are free.
- **Homebrew route:**
  - It relies on formula installs staying unquarantined, which holds in Homebrew 7.x. If that changes, users fall back to `--HEAD` or removing the quarantine flag by hand, or notarization ($99/year) becomes necessary.
  - Macs managed by MDM may block ad-hoc-signed apps whatever the install route.
- **Developer machine:** `heres` can be on PATH twice: the `install.sh` link and Homebrew's. The first in PATH wins; `docs/install.md` says so.
- **Between steps 3 and 4,** the README installs from source only. Step 4 adds Homebrew.
- **Rollback:**
  - Steps 1, 2 and 4's repo changes: revert their pull requests.
  - The ruleset and settings: edit them back.
  - Release: delete the GitHub release and tag.
  - Tap: remove the formula commit.

## Step index

| # | Step | Depends on | Verified by |
|---|---|---|---|
| 1 | Product README and `docs/`: README rewritten, `docs/` split out, screenshots, references repointed, `feature-plans/README.md`, `CLAUDE.md` | `agent-plugin` merged | Tests; every README section's content found in `docs/`; link check; screenshot and README review; launch (asked first) for the screenshots |
| 2 | CI and contributor files: `ci.yml`, Dependabot, `CONTRIBUTING.md`, `CODE_OF_CONDUCT.md`, `SECURITY.md`, issue forms, pull request template, `CODEOWNERS`, `CLAUDE.md` | 1 | CI green on the step's pull request in the private repo; the user reviews the rules |
| 3 | Publish (run attended): rewritten history pushed to the fresh public repo, repo settings and ruleset, labels, local working copy switched | 2, `claude-tools` public | Rewrite audit: same commit count and trees, no Gmail address, no `(#N)` subjects; push confirmed by the user; CI green on `main`; a test pull request shows the ruleset; marketplace added from the public repo |
| 4 | Release pipeline and Homebrew (run attended): `package.sh`, `build.sh` sandbox flag, release workflow and notes, install docs, formula, first release | 3 | `package.sh` locally; green release run; `brew install` from the tap: no quarantine, `codesign --verify`, `brew test`, `brew audit`; `--HEAD` build; launch (asked first) via `heres .` |

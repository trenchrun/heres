# Public release — plan summary

## Goal

Publish Heres free and open source (MIT): a public GitHub repo, and an install from a personal Homebrew tap that needs no Apple Developer account and no Xcode.

Runs after `rebrand` has merged: that plan renames the app, brands it and adds the license, README and About links. It also runs after `agent-context`: that plan's skills ship in the app, which writes them to its Application Support folder, and step 2's caveats link them from there. `feature-plans/backlog.md` places this plan in the run order.

The GitHub handle is `trenchrun`.

## Scope

- **Pre-publish refresh:** when `main` has gained features since `rebrand`, the screenshots and the README's feature list and usage are brought up to date.
- **Publishing:** a fresh public repo `trenchrun/heres`, carrying `main`'s history with author and committer emails rewritten to the GitHub no-reply address. The private `gitview` repo stays private and unchanged, as the archive.
- **Release and Homebrew:**
  - A packaging script.
  - A tag-triggered GitHub Actions release that builds, tests and attaches the archive.
  - A tap `trenchrun/homebrew-tap` with formula `heres`: a prebuilt download as the default, and a source build with `--HEAD`.
  - README install docs.

## Out of scope

- Mac App Store, Developer ID signing, notarization, paid tiers or license keys.
- Intel builds. Homebrew 7 moved Intel macOS to Tier 3, with removal on 2027-09-01.
- A Homebrew cask. Casks are quarantined and fail Gatekeeper without notarization.
- Submission to homebrew-core, which requires source builds and notability.
- A GitHub social preview image, a landing page, a demo GIF.
- CI on pushes and pull requests, and automated tap bumps. The release workflow runs the tests itself.
- In-app update checks. `brew upgrade` covers updates.

## Approach

1. **Install through a formula, not a cask.**
   - Homebrew doesn't quarantine what a formula installs, so the ad-hoc-signed app opens normally.
   - The formula downloads the release archive, so users need no build tools.
   - `--HEAD` builds from source with Command Line Tools 16 or later. CLT 16.4 was verified to build a clean `git archive` copy with `scripts/build.sh release`: arm64, minimum macOS 14.0, valid ad-hoc signature.
2. **Publish rewritten history to a new repo rather than flipping the private one.** GitHub keeps pull request #1's original commits reachable, so a rewrite pushed to the existing repo would still expose the Gmail address.
   - The rewrite runs on a scratch clone and changes only email fields (and names, if pseudonymous).
   - Every rewritten commit keeps its tree.

## Dependencies

Before step 1, confirm these versions are still current; the open questions say what changes if not.

- **Runtime:** none new.
- **Build:**
  - Xcode 16.4 (Swift 6.1) locally and in CI.
  - CLT 16 or later for `--HEAD` builds.
- **CI:**
  - GitHub-hosted `macos-15` runner with Xcode 16.4, which matches the local toolchain.
  - `actions/checkout@v4`.
  - `actions/setup-node@v4` with Node 24 for the web tests.
  - The preinstalled `gh` to create the release.
- **Users:** Homebrew 7.x on Apple Silicon with macOS 14 or later.
- **Accounts the user sets up:**
  - The public repos `heres` and `homebrew-tap`.
  - GitHub's "Keep my email addresses private" setting.
- **Authorization:** approving this plan approves the `CLAUDE.md` edits its steps list.

## Open questions and defaults

| Question | Default | What would change it |
|---|---|---|
| Identity on the public project | The one `rebrand` step 3 chose for the LICENSE. Credited: the real author name stays in commits | Pseudonymous: step 1's rewrite also replaces the author name |
| Trademark on "Heres" | `rebrand`'s aggregator check found no live mark in software classes. The user checks USPTO and EUIPO directly before step 1 | A registered mark in software classes (9, 42): rename before publishing |
| First public version | `CFBundleShortVersionString` when step 2 runs (0.1.0 today), tagged `v<version>` | — |
| Tap updates | Manual: the release notes give the url and sha256 for the formula | Frequent releases: a workflow job with a fine-grained token pushes the bump |
| CI runner | `macos-15` with Xcode 16.4 | The project moving to Xcode 26, or the image's retirement: `macos-26` |
| Local working copy after publishing | A fresh clone at `~/Projects/heres`. The old folder keeps the private repo as its remote | Keeping the old folder: re-point its remotes and reset `main` to the rewritten history |

## Risk and rollback

- **What the app writes:** unchanged. The history rewrite runs on a scratch clone, never on the working repo.
- **Publishing can't be undone:**
  - Public content can be forked or cached, so the audits run before the push: no Gmail address in commit metadata, messages or files, no secrets, and ignored local files staying out.
  - The identity is fixed by the LICENSE in history: the rewrite changes metadata only, never files.
  - Rollback is limited to making the repo private or deleting it.
- **Homebrew route:**
  - It relies on formula installs staying unquarantined, which holds in Homebrew 7.x. If that changes, users fall back to `--HEAD` or removing the quarantine flag by hand, or notarization ($99/year) becomes necessary.
  - Macs managed by MDM may block ad-hoc-signed apps whatever the install route.
- **Developer machine:** `heres` can be on PATH twice: the `install.sh` link and Homebrew's. The first in PATH wins; the README says so.
- **Rollback:**
  - The refresh and step 2's repo changes: revert their commits.
  - Release: delete the GitHub release and tag.
  - Tap: remove the formula commit.

## Step index

| # | Step | Depends on | Verified by |
|---|---|---|---|
| 1 | Publish (run attended): screenshots and README refreshed, rewritten history pushed to the fresh public repo, local working copy switched | `rebrand` merged | Screenshot and README review; rewrite audit: same commit count and trees, no Gmail address in metadata, messages or files; push confirmed by the user; public repo page checked |
| 2 | Release pipeline and Homebrew tap (run attended): `package.sh`, `build.sh` sandbox flag, release workflow, formula, install docs, first release | 1 | `package.sh` locally (archive contents, signature, no quarantine, arm64, minimum macOS 14); green release run; `brew install` from the tap: no quarantine, `codesign --verify`, `brew test`, `brew audit`; `--HEAD` build; launch (asked first) via `heres .` |

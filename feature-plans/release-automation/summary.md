# Release automation — plan summary

## Goal

A release takes three actions: run `scripts/bump-version.sh <version>`, open a pull request, merge it. When CI passes on the merged commit, the release workflow tags it, builds, signs, notarizes and publishes the GitHub release, and updates the Homebrew cask.

## Scope

- **Bump script.** `scripts/bump-version.sh <major>.<minor>.<patch>` sets `CFBundleShortVersionString` and `CFBundleVersion` in `resources/Info.plist` and `version` in `plugin/.claude-plugin/plugin.json`.
  - It refuses a version that isn't three integers without leading zeros, and one that isn't higher than the current version. `CFBundleShortVersionString` takes only three integers, so there are no prerelease or build suffixes.
  - It edits files only. Committing and opening the pull request stay with the maintainer.
- **Release on merge.** `.github/workflows/release.yml` runs when CI completes successfully on `main`, or from Actions › Release › Run workflow on `main`. The tag-push trigger goes: the workflow makes the tag itself.
  - It releases the commit CI tested, when that commit's version is still `main`'s and has no published release.
  - It handles a commit that's no longer `main`'s tip, concurrent runs, CI runs that skipped `test`, and reruns after a failure. See Approach.
- **Cask update.** After the release, a job pushes the new `version` and the disk image's `sha256` to `Casks/heres.rb` on the tap's `main`, in one commit `heres <version>`. It authenticates with `HOMEBREW_TAP_TOKEN`, a fine-grained token with write access to the tap only.
- **Docs.** The release process in `CLAUDE.md` (Commands › Release), `CONTRIBUTING.md` (Releases) and `docs/development.md` (Releases): the bump script, what triggers a release, retries, withdrawing a release, and the new secret. Approving this plan approves the `CLAUDE.md` edits its steps list.

## Out of scope

- Changes to signing, notarization, `scripts/package.sh` and `ci.yml`.
- Prerelease versions.
- A tag ruleset in `trenchrun/heres`: it would block the workflow's tag push, because `GITHUB_TOKEN` can't bypass rulesets.
- CI in the tap (`brew style`, `brew audit`), and cask updates through pull requests.
- Excluding the bump pull request from the generated notes.
- Skipping the release job's tests when CI already tested the commit.
- Adding actionlint or shellcheck to CI.

## Approach

1. **Triggers.** `workflow_run` on `CI` with `types: [completed]` and `branches: [main]`, and `workflow_dispatch`.
   - The branch filter matches the triggering run's head branch, which a fork's pull request can name `main`. So the `check` job also requires that the triggering run succeeded, that its event was `push`, and that its head repository is this repository.
   - Run workflow is accepted only on `refs/heads/main`.
   - A tag pushed with `GITHUB_TOKEN` starts no workflow, so tagging and releasing stay in this one workflow.
2. **Concurrency.** One run at a time: a workflow-level group `release` with `cancel-in-progress: false`. A newer queued run replaces an older queued one. That's safe because every run decides from the state when it starts. The tag push is the final compare-and-set: it fails if the tag appeared meanwhile.
3. **Three jobs.**
   - `check`, on `ubuntu-24.04`: decides, in seconds, so ordinary merges never start a macOS runner.
   - `release`, on `macos-15`: today's job, plus the tag step.
   - `cask`, on `ubuntu-24.04`: updates the tap.
4. **The decision.** The commit `S` is the triggering run's `head_sha`, or `main`'s tip for Run workflow. In order:
   1. `S` must be an ancestor of `main`, or the run fails. `main` refuses force pushes, so every commit pushed to it stays an ancestor.
   2. `V` is `version` in `plugin/.claude-plugin/plugin.json` at `S`. It must be three integers, or the run fails.
   3. If `main`'s tip has another version, the run releases nothing and says why in a notice. A version `main` has moved past is never released.
   4. If the newest published release is higher than `V`, the run fails: `main` went backwards.
   5. `release` = there is no published release `v<V>`. Only a 404 counts as absent; any other API failure fails the run.
   6. If `release` is true and the tag `v<V>` already exists, `S` becomes the tag's commit. That commit must be an ancestor of `main` and hold `V`, or the run fails. Every retry then releases the same commit, whoever made the tag.
   7. `cask` = the tap's `Casks/heres.rb` names a version other than `V`.
   - The check reads `plugin.json` with Node, since Ubuntu has no `plutil`. `PluginTests` keeps it equal to `Info.plist`, and the `release` job checks again with `plutil` before building.
   - Untested commits can't be released. The `release` job runs `swift test` and the web tests itself, as today, whatever CI ran. That covers a docs-only commit whose CI skipped `test`.
5. **Tagging.** It happens after packaging succeeds, so a failed build leaves no tag. Then:
   - **Tag `v<V>` absent:** make an annotated tag on `S` with the message `Heres <V>`, as `github-actions[bot]`, and push only that ref.
   - **Present and on `S`:** reuse it. It was made by hand or by an interrupted run.
   - **Present on another commit:** fail, naming both commits. Only a tag made after the check ran can get here.
   - The release is created as today, with the tag name from the check instead of `GITHUB_REF_NAME`. A draft for `v<V>` left by an interrupted run is deleted first.
6. **Cask update.** It runs when `cask` is true and the `release` job either succeeded or was skipped because the release already exists. So a failed cask update is retried on its own.
   - It downloads the release's disk image and its `.sha256` asset, and the image's computed sha256 must equal the asset's.
   - It changes the values of the cask's `version` and `sha256` lines, and checks that the diff touches exactly those two lines.
   - It commits `heres <V>` as `github-actions[bot]` and pushes to the tap's `main`. If the tap moved meanwhile, the push fails.
   - Git authenticates through `gh auth setup-git` with `GH_TOKEN` set to the secret, so the token appears in no URL or config file.
7. **Retries.**
   - Re-run failed jobs on the failed run.
   - Run workflow on `main`.
   - Any later successful CI run on `main` retries an unreleased version, or a cask behind it.
   - A tag pushed by hand, on a commit of `main` that holds the version, is the commit released.
8. **Bump script.**
   - It finds the repo root from its own path, as `scripts/package.sh` does, and validates everything before writing anything.
   - `plutil -replace` changes only the two `<string>` lines of `Info.plist`, as checked on a copy.
   - `plutil` would rewrite `plugin.json` onto one line, so the script edits only that file's `"version"` line.
   - It reads all three values back and fails if one differs.

## Dependencies

None new. The workflow uses only tools preinstalled on GitHub's runners or already used by the project: `gh`, `git`, Node (`ubuntu-24.04` ships it, and the web tests use it), GNU `sort -V`, `sha256sum` and `plutil`. Actions stay pinned to SHAs. actionlint 1.7.12 and shellcheck 0.11.0 are already installed on the maintainer's Mac. They run locally during implementation and are not added to the repo or CI.

## Done by hand

Before the next release:
1. **Create a fine-grained personal access token.**
   - Resource owner: `trenchrun`.
   - Repository access: only `trenchrun/homebrew-tap`.
   - Permissions: Contents, read and write. Metadata, read, is added by GitHub.
   - Expiration: your choice, since personal accounts may choose none. GitHub also revokes a fine-grained token unused for a year.
2. **Add it to `trenchrun/heres`** as the repository secret `HOMEBREW_TAP_TOKEN`: `gh secret set HOMEBREW_TAP_TOKEN -R trenchrun/heres`.
3. **Optional: a ruleset on the tap's `main`** that blocks force pushes and deletion, with no bypass. Only your account can push to the tap today, but a leaked token could rewrite or delete `main`. The job's fast-forward push is unaffected.

Nothing changes in `trenchrun/heres`' ruleset or Actions settings. The default token permission stays read, and the `release` job asks for `contents: write`, as today. The `main` ruleset covers only the default branch, so the tag push isn't blocked.

## Open questions and defaults

| Question | Default, and why | What would change it |
|---|---|---|
| Release tests when CI already tested `S` | Always run. They cover docs-only commits whose CI skipped `test`, and the v0.2.0 run took 5 minutes in all | Releases becoming slow: skip them when CI's `test` job succeeded on `S` |
| A version `main` has moved past | Not released. Releasing it would mark an older version as latest and downgrade the cask | Wanting every version published |
| Tagger | `github-actions[bot]`, unsigned. v0.2.0's tag is unsigned too | Wanting signed tags: tag by hand from a machine with the key, which the workflow reuses |
| Testing the workflow's logic | actionlint, review against Approach 4–7, and live runs. The logic depends on GitHub's events and API, and testing it would need a harness the project doesn't have | A bug in the decision: move it into a script with tests |

## Risk and rollback

- **Blast radius:**
  - The whole release path in `release.yml`.
  - The tap's `main`, which every `brew upgrade` reads.
  - The two version files the script edits.
  - No app code, stored preferences or git requests change, so the read-only guarantee is untouched.
- **What could break:**
  - **Merging a bump publishes.** There's no separate tag decision any more: merging a version bump to `main` publishes a signed release to users.
  - **A wrong sha256 breaks every Homebrew install.** The cask job hashes the downloaded image against the release's asset and changes only the two lines.
  - **A leaked `HOMEBREW_TAP_TOKEN` can push a cask** pointing anywhere. It's scoped to the tap. Only workflows in `trenchrun/heres` see it: forks' pull requests get no secrets, and only the maintainer can push branches. The optional tap ruleset limits what it can rewrite.
  - **Signing secrets on untrusted code.** `workflow_run` runs with secrets, so the check's event, repository and ancestor-of-`main` conditions keep untrusted code from reaching them.
  - **Deleting a release republishes it.** A release deleted while its version is still `main`'s is published again by the next successful CI run. So to withdraw a release, merge a higher version first. `docs/development.md` says so.
  - **The first automated release is the end-to-end test** of the tag and cask parts. A failure there falls back to today's manual steps: Run workflow, or a tag on the right commit, and the cask by hand.
- **Rollback:**
  - Revert the step's commits: `release.yml` returns to the tag-push trigger, and the bump script is independent.
  - To undo a bad release: merge a higher version, then delete the release and tag, and revert the tap's commit.

## Step index

Expected size: about 500 lines including tests and docs. That's a low workload.

| # | Step | Depends on | Verified by |
|---|---|---|---|
| 1 | `scripts/bump-version.sh` with its tests, and the docs' bump sentence | — | `swift test --filter BumpVersionTests` and `PluginTests`; `shellcheck scripts/bump-version.sh` |
| 2 | Release on merge: `release.yml`'s triggers, `check`, `release` and `cask` jobs, and the release docs | 1 | `actionlint .github/workflows/release.yml`; review against Approach 1–7. After merging, the run that `main`'s CI starts and a Run workflow on `main` each end with "nothing to release", with `release` and `cask` skipped. The next release runs end to end |

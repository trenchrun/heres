# Step 2: Release on merge

## Goal

When CI succeeds on a `main` commit whose version has no release, `release.yml` tags that commit, builds, signs, notarizes and publishes the release, then pushes the new version and sha256 to the tap's cask. Run workflow on `main` does the same on demand. The release docs describe the new process, its retries and the secret it needs.

## Files affected

- `.github/workflows/release.yml`:
  - the triggers, permissions and concurrency;
  - the new `check` and `cask` jobs;
  - the `release` job's version check, its new tag step, and the tag name it releases.
- `CLAUDE.md`: Commands › Release describes release on merge.
- `CONTRIBUTING.md`: Releases, the same for contributors.
- `docs/development.md`: Releases, covering the decision, retries, withdrawing a release, and `HOMEBREW_TAP_TOKEN`.

## Change surface

### Workflow level

- **Triggers:**

  ```yaml
  on:
    workflow_run:
      workflows: [CI]
      types: [completed]
      branches: [main]
    workflow_dispatch:
  ```

  The `push: tags` trigger is removed. `workflow_dispatch` takes no inputs.
- **Permissions:** `contents: read`. Only the `release` job asks for `contents: write`.
- **Concurrency:** group `release`, `cancel-in-progress: false`.
- **Actions:** pinned to the SHAs `ci.yml` uses.

### `check` job

- **Runner:** `ubuntu-24.04`, with a 5-minute timeout.
- **Condition:** runs on `workflow_dispatch`, or when the triggering run (`github.event.workflow_run`) meets all three:
  - its `conclusion` is `success`;
  - its `event` is `push`;
  - its `head_repository.full_name` is `github.repository`.
- **Checkout:** at the commit `S`, with `fetch-depth: 0`, so that `origin/main` and the tags are present.

Outputs, the interface the other two jobs read:

| Output | Value |
|---|---|
| `sha` | the full SHA of `S`, the commit to release |
| `version` | `V`, such as `0.3.0` |
| `release` | `true` when the `release` job must run, else `false` |
| `cask` | `true` when the `cask` job must run, else `false` |

The decision, in order. Any failure is an `::error::` that names what was expected.
1. **`S`** is `github.event.workflow_run.head_sha`. On `workflow_dispatch` it's `github.sha`, and a dispatch on any ref other than `refs/heads/main` fails.
2. **`S` must be on `main`:** `git merge-base --is-ancestor S origin/main`, or the job fails.
3. **`V`** is `version` in `plugin/.claude-plugin/plugin.json` at `S` (`git show`), read with `node`. It must match `<major>.<minor>.<patch>` as the bump script defines it.
4. **`M`** is the same value at `origin/main`. If `M` ≠ `V`, both flags are `false` and a notice says that `main` is at `M`, so there's nothing to release for `V`.
5. **The newest published release.** If there is one and GNU `sort -V` orders `V` below its version, the job fails: `main` went backwards.
6. **`release`** is `true` when `GET repos/{repo}/releases/tags/v<V>` answers 404. It's `false` when the release exists. Any other failure fails the job.
7. **An existing tag.** If `release` is `true` and the tag `v<V>` exists (`git ls-remote`, peeled with `^{}`), `S` becomes the tag's commit. That commit must pass rule 2 and hold `V` at rule 3's path, or the job fails.
8. **`cask`** is `true` when the `version "…"` line of `Casks/heres.rb` on `trenchrun/homebrew-tap`'s `main` names a version other than `V`. The job reads it with `gh api` and `github.token`, since the tap is public. A cask it can't read, or one without that line, fails the job.
9. **Notice.** One notice states the outcome:
   - the release to make and its commit;
   - only the cask to update;
   - or nothing to do, and why.

### `release` job

- **Runs:** `needs: check`, when `needs.check.outputs.release == 'true'`.
- **Settings:** `permissions: contents: write`, on `macos-15` with a 45-minute timeout, as today.
- **Checkout:** at `needs.check.outputs.sha`.
- **Check the version.** This replaces "Check the tag against the version". `CFBundleShortVersionString` in `resources/Info.plist`, read with `plutil` as today, must equal `needs.check.outputs.version`. Otherwise the job fails naming both.
- **Unchanged:** setup-node, Xcode 16.4, removing the system LFS filter, `swift test --no-parallel`, the web tests, signing setup, Package and the always-run cleanup.
- **Tag.** This new step runs after Package and before the release is created. The tag's remote state comes from `git ls-remote --tags origin`, peeled.
  - **Absent:** make an annotated tag `v<V>` on `S` with the message `Heres <V>`, as `github-actions[bot] <41898282+github-actions[bot]@users.noreply.github.com>`. Push only `refs/tags/v<V>`. The checkout's credentials, `GITHUB_TOKEN` with `contents: write`, allow the push. A rejected push fails the job.
  - **Present on `S`:** reuse it, with a notice.
  - **Present on another commit:** fail, naming both commits.
- **Create the release.**
  - The tag is `v<V>`, from the check's `version`, in place of `GITHUB_REF_NAME`. The notes, title, assets and `--verify-tag` stay as they are.
  - First, a draft release with tag `v<V>`, left by an interrupted run, is deleted. The tag itself is kept: no `--cleanup-tag`.

### `cask` job

- **Runs:** `needs: [check, release]`, on `ubuntu-24.04` with a 10-minute timeout and `permissions: contents: read`.
- **Condition:** `!cancelled()`, `needs.check.outputs.cask == 'true'`, and `needs.release.result` is `success` or `skipped`. `skipped` means the release already existed, so the cask update can be retried on its own.

Steps:
1. `HOMEBREW_TAP_TOKEN` must be set. Otherwise it fails with an error naming the secret and `docs/development.md`, as the signing step does for its secrets.
2. **Download and verify, with `github.token`.**
   - It runs `gh release download v<V>` for `heres-<V>-arm64.dmg` and `heres-<V>-arm64.dmg.sha256`.
   - `sha256sum` of the image must equal the first field of the `.sha256` asset. Its format is `<64 hex>  <file>`, as `scripts/package.sh`:119 writes it.
3. **Clone the tap, with the tap token.** `GH_TOKEN` is set to the secret and `gh auth setup-git` runs. Then the job clones `https://github.com/trenchrun/homebrew-tap.git` at depth 1. The token appears in no URL, command line or config file.
4. **Already up to date.** If the cask's `version` is already `V`, a notice says so and the job ends.
5. **Edit.** The job replaces the values of the cask's two lines `  version "<v>"` and `  sha256 "<64 hex>"` (`Casks/heres.rb`:2–3). `git diff --numstat` must then show exactly `2 2 Casks/heres.rb`. Otherwise the job fails.
6. **Commit and push.**
   - Commit as `github-actions[bot]` with the subject `heres <V>` and no body.
   - Push `HEAD:main`. A rejected push, because the tap moved, fails the job. Re-running it starts over.

### Docs

- **`CLAUDE.md` Commands › Release** describes the whole flow:
  - The bump pull request is made with `scripts/bump-version.sh <version>`.
  - When it merges and CI passes on `main`, `.github/workflows/release.yml` tags `v<version>` on that commit, tests, signs and notarizes with the repository secrets, packages, and publishes the GitHub release. The notes are grouped by the pull requests' labels (`.github/release.yml`).
  - It then pushes the version and the disk image's sha256 to `Casks/heres.rb` in `trenchrun/homebrew-tap`.
  - Actions › Release › Run workflow retries for `main`.
- **`CONTRIBUTING.md` Releases.** Merging a version bump is the release. The workflow tags, publishes and updates the cask.
- **`docs/development.md` Releases:**
  - **The decision:**
    - which commit is released;
    - when nothing is released (`main` moved to another version);
    - when the run fails: a commit not on `main`, a version lower than the latest release, a tag on another commit.
  - **Retries:**
    - re-run failed jobs;
    - Run workflow on `main`;
    - the next successful CI run on `main`;
    - a tag pushed by hand, on a commit of `main` that holds the version, is the commit released;
    - pushing a tag doesn't start a release.
  - **Withdrawing a release:** merge a higher version first. Otherwise the next successful CI run publishes it again.
  - **`HOMEBREW_TAP_TOKEN`:**
    - a fine-grained personal access token, resource owner `trenchrun`, repository access only `trenchrun/homebrew-tap`, with Contents read and write;
    - added with `gh secret set HOMEBREW_TAP_TOKEN -R trenchrun/heres`;
    - without it the release still publishes and the `cask` job fails.
  - **The optional tap ruleset:** blocks force pushes and deletion of `main`, with no bypass.

## Verification

Workflows have no automated tests in this project. The step is verified like this:

- **`actionlint .github/workflows/release.yml`:** no findings. actionlint runs shellcheck on the `run:` scripts, since shellcheck is installed. Neither is added to the repo.
- **Review against these cases.** Each must reach its outcome by reading the YAML:

| Situation | Outcome |
|---|---|
| CI succeeds on a pull request, a fork's included, even from a branch named `main` | `check` skipped (event `pull_request`) |
| CI fails or is cancelled on `main` | `check` skipped |
| A merge that doesn't change the version (v0.2.0 released, cask at 0.2.0) | `check`: nothing to do. `release` and `cask` skipped |
| A bump to 0.3.0 merges and its CI succeeds | Tag on the bump commit, release published, cask pushed |
| Another commit merges before the bump's CI finishes | The bump's run releases the bump commit. The later run finds the release and an up-to-date cask, so it does nothing |
| Bumps to 0.3.0 and then 0.4.0 merge before 0.3.0's CI finishes | 0.3.0's run: `main` is at 0.4.0, nothing to do. 0.4.0's run releases it |
| The build or notarization fails | No tag. Re-run, Run workflow, or the next CI success on `main` releases it |
| The run fails after pushing the tag | Any retry finds the tag, checks out its commit and reuses the tag |
| A tag pushed by hand on a commit of `main` holding the version | That commit is released |
| A tag pushed by hand on a commit with another version | `check` fails, naming it |
| The cask push fails, or `HOMEBREW_TAP_TOKEN` is missing | The release stays published. Re-running failed jobs reruns only `cask`, and the next CI success runs `cask` alone |
| Run workflow on a branch other than `main` | `check` fails |
| `main`'s version is lower than the newest release | `check` fails |

- **After merging, by the maintainer.** Dispatching a workflow is an outward action, so ask first.
  - The run that CI's success on `main` starts ends with "nothing to do", and `release` and `cask` are skipped.
  - Run workflow on `main` gives the same result.
- **The next release** runs end to end, after the token and secret listed in the summary under Done by hand are in place.

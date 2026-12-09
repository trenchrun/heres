# Step 1 — Gone-upstream worktrees in Clean Up

## Goal

GitCore's cleanup candidates include each linked worktree with no uncommitted changes whose branch's upstream is gone but which isn't merged into the base, with its upstream and the count of commits the base lacks. Its branch is listed with it and takes the same reason. The Clean Up overlay shows both under Check first, unticked. The scripted `z` worktree records the case for the web tests and mock mode, and `docs/cli.md` describes it.

## Files affected

| File | Change |
|---|---|
| `Sources/GitCore/CleanupCandidates.swift` | `CleanupWorktree.Reason.upstreamGone`; the candidate rule; the tied branch takes the worktree's reason; the JSON's `upstream` and `unmerged` on worktrees |
| `Tests/GitCoreTests/CleanupCandidatesTests.swift` | Scenario worktrees with gone upstreams; the new and updated tests below |
| `web/js/cleanup.js` | `worktreeItem` places `upstreamGone` worktrees under Check first, unticked, with the gone-upstream detail |
| `web/test/cleanup.test.js` | Expectations for `z`, its branch and the no-base candidates; the new cases below |
| `Sources/RepoBuilder/ScriptedRepo.swift` | `z` tracks `origin/z`, which doesn't exist; the comment above `z` says so |
| `web/test/fixtures/scripted.json` | Regenerated |
| `web/test/overview.test.js` | z's notes gain "Upstream gone" |
| `docs/cli.md` | Clean Up…: these worktrees under Check first and in the no-base case |

Other web tests whose recorded expectations move with z's upstream or tracking line are updated to the new recording. `branches.test.js` is the one most likely to be affected. Regenerating may leave the other fixture files unchanged.

## Change surface

### Type

```swift
/// A linked worktree Clean Up can remove: merged, clean and unlocked; clean and unlocked with its upstream gone; or unlocked with its folder gone.
public struct CleanupWorktree: Sendable, Equatable {
    public enum Reason: Sendable, Equatable { case merged(WorktreeMerge), folderMissing, upstreamGone(upstream: String, unmerged: Int?) }
    // path, branch, head, reason: unchanged
}
```

`upstream` is the full ref, such as `refs/remotes/origin/z`. `unmerged` counts HEAD's commits the base lacks, and is nil without a base.

Example:

```swift
CleanupWorktree(path: path, branch: "refs/heads/z", head: tip, reason: .upstreamGone(upstream: "refs/remotes/origin/z", unmerged: 1))
```

### The candidate rule (`cleanupCandidates()`)

The signature is unchanged. For each overview entry, in `worktree list` order:

1. A `remove` hint: `merged` with the comparison's merge, as today.
2. A `prune` hint: `folderMissing`, as today.
3. No hint: `upstreamGone` when all of these hold, else it isn't listed:
   - the entry isn't the main worktree;
   - it has a branch, and the branch tips read gives that branch a gone upstream;
   - it is unlocked and not prunable, its `error` is nil and its `uncommitted` is 0;
   - its comparison's `merged` is nil, or it has no comparison.

   The reason's `upstream` is that tip's upstream, and its `unmerged` is the comparison's `ahead`, or nil without a comparison.
4. An `unlock` hint: not listed, as today.

The branch tips (`for-each-ref … refs/heads`) are read before the worktree candidates are chosen. The exclusion of branches checked out in kept worktrees, and the base-branch exclusions, then run as today on the tips.

The branch of an `upstreamGone` worktree takes the worktree's reason, upstream and count, and names the worktree. This is how a merged worktree's branch already takes its merged state. It doesn't go through the content check and doesn't count toward `unchecked`.

No new git command runs.

### Interface: the `cleanupCandidates` reply

Each entry of `candidates.worktrees`:

```
{ path, branch: string|null, head: string|null,
  reason: 'merged'|'folderMissing'|'upstreamGone',
  merged: {by, commit?}|null,
  upstream: string|null,   // the full upstream ref; null unless reason is upstreamGone
  unmerged: number|null }  // null unless reason is upstreamGone and there is a base
```

Branch entries are unchanged. An `upstreamGone` worktree's branch is an `upstreamGone` branch entry whose `worktree` names it.

### View: the Clean Up overlay

The view's code doesn't change; `cleanupItems` decides these states:

| Item | Section | Ticked | Enabled | Detail / reason |
|---|---|---|---|---|
| `upstreamGone` worktree | Check first | no | yes | `<branch> · Upstream <upstream> is gone · <n> commit(s) not in <base>`; without a base, `<branch> · Upstream <upstream> is gone`; with a session, the session note appended |
| … the shown worktree | Check first | no | no | the existing "Shown in this window" reason |
| its branch, worktree unticked | Check first | no | no | "Removed only with `<worktree>`" |
| its branch, worktree ticked | Check first | no | yes | — |

Check first keeps listing its worktrees before its branches.

### Scripted repo

`branch.z.remote = origin` and `branch.z.merge = refs/heads/z`. `refs/remotes/origin/z` is never created. Nothing else changes: no commits, refs or worktrees are added.

## Verification

Tests first, each failing before the change:

- **`swift test --filter CleanupCandidatesTests`** (integration, shared scenario). The scenario gains:
  - `parked`: a worktree with one commit on a new file and a gone upstream, clean;
  - `parked-dirty`: like `parked`, with an untracked file;
  - `parked-locked`: like `parked`, locked;
  - a gone upstream on `done`, which stays merged.

  Tests:
  - `parked` is listed with `.upstreamGone(upstream: "refs/remotes/origin/parked", unmerged: 1)`, and its branch with the same reason and `worktree` naming it;
  - `parked-dirty` and `parked-locked` are left out, and so are their branches;
  - `done`, merged with a gone upstream, keeps `.merged(.content(…))`;
  - the order test and the JSON test include `parked`. Every worktree entry carries `upstream` and `unmerged`, null for `merged` and `folderMissing`;
  - the no-base test (rename it to name the new case) adds a clean worktree with a gone upstream, listed with `unmerged: nil`.
- **`swift run make-fixtures`**, then **`node --test web/test/cleanup.test.js`**:
  - the default summary lists `z` (worktree) under Check first, unticked and enabled, and branch `z` under Check first, unticked and disabled;
  - z's worktree and branch details, the branch's reason "Removed only with z";
  - ticking `z` enables its branch unticked, and `cleanupRequest` then holds only the worktree;
  - without a base, `z`'s detail drops the count. The test's `noBase` keeps `upstreamGone` worktrees with `unmerged: null`;
  - with a session open in `z`, the detail adds the session note;
  - with `z` as the shown worktree, it and its branch are disabled with the shown reason.
- **`node --test 'web/test/**/*.test.js'`** and **`swift test`**: all pass. Expectations change only where the recording moved.
- **Mock-mode review** (`scripts/dev.sh`, the scripted fixture). Open Clean Up…:
  - Check first shows `z` with its detail and branch `z` disabled;
  - ticking `z` enables its branch unticked and the button reads "Clean Up 1 Item". Running it shows "Removed" on `z`;
  - running with the default ticks plus `z` and its branch shows each item's result, and the footer's summary counts them.
- **A launch, asked first:** a scratch clone with a linked worktree on a branch that was squash-merged after the base changed one of its files, with its remote branch deleted and fetched with prune. Clean Up lists the worktree under Check first, with its count. Removing it leaves its branch, and the overview no longer lists it.

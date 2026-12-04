# Step 7 — GitCore: cleanup candidates

## Goal

GitCore computes what Clean Up can remove: linked worktrees and local branches you're done with, against the base the overview detects. The page gets them from a `cleanupCandidates` request. The scripted repo gains the one state it lacks, an unmerged branch with a gone upstream, and the fixtures record the reply.

## Files affected

| File | Change |
|---|---|
| `Sources/GitCore/GitCommand.swift` | Read builders `branchTips`, `mergedBranches(into:)` and `unmergedCount(tip:base:)` |
| `Sources/GitCore/CleanupCandidates.swift` | New: the candidate types, their JSON, `GitClient.cleanupCandidates()` and `BridgeReply.cleanupCandidates(on:)` |
| `Sources/GitCore/WorktreeState.swift` | `mergedByContent` becomes internal, for the branch check |
| `Sources/GitCore/WorktreeOverview.swift` | `base(parsing:)` becomes internal |
| `Sources/GitCore/BridgeRequest.swift` | New request `cleanupCandidates`, no params |
| `Sources/Heres/Bridge.swift` | Routes `cleanupCandidates` to `BridgeReply.cleanupCandidates(on:)` |
| `Sources/RepoBuilder/ScriptedRepo.swift` | A branch `abandoned` with a gone upstream (see Fixtures) |
| `Sources/make-fixtures/main.swift` | Records `cleanupCandidates`, writing recorded paths for real ones as for the `worktrees` reply |
| `Tests/GitCoreTests/GitCommandTests.swift` | The three builders' arguments; they're in `readCommands()`, so they're checked not to write |
| `Tests/GitCoreTests/CleanupCandidatesTests.swift` | New: integration tests on temporary repos |
| `Tests/GitCoreTests/BridgeRequestTests.swift` | Decoding `cleanupCandidates`; a param is rejected |
| `web/test/fixtures/scripted.json` | Regenerated |
| `web/test/*.test.js` that list the scripted refs (`filter.test.js` among them) | Expectations gain `abandoned`, without weakening |

## Change surface

### Git commands (read-only)

| Builder | Command | Output the parser relies on |
|---|---|---|
| `branchTips` | `for-each-ref --format=%(refname)%00%(objectname)%00%(upstream)%00%(upstream:track,nobracket)%00%(committerdate:unix) refs/heads` | One line per branch, five NUL-separated fields. The track field is `gone` for a configured upstream whose ref is missing (verified with a remote configured) |
| `mergedBranches(into base: CommitHash)` | `for-each-ref --merged=<base> --format=%(refname) refs/heads` | One ref name per line: the branches whose tips the base reaches |
| `unmergedCount(tip: CommitHash, base: CommitHash)` | `rev-list --count --end-of-options <tip> ^<base> --` | One number |

### Types

```swift
/// What Clean Up can remove, against the detected base; `unchecked` counts unmerged branches past the content check's cap.
public struct CleanupCandidates: Sendable, Equatable {
    public let base: WorktreeBase?
    public let worktrees: [CleanupWorktree]
    public let branches: [CleanupBranch]
    public let unchecked: Int
    public var json: JSONValue { get }
}

/// A linked worktree Clean Up can remove: merged, clean and unlocked, or unlocked with its folder gone.
public struct CleanupWorktree: Sendable, Equatable {
    public enum Reason: Sendable, Equatable { case merged(WorktreeMerge), folderMissing }
    public let path: String
    public let branch: String?
    public let head: CommitHash?
    public let reason: Reason
}

/// A local branch Clean Up can delete; `worktree` names the listed worktree that has it checked out and must go first.
public struct CleanupBranch: Sendable, Equatable {
    public enum Reason: Sendable, Equatable { case merged(WorktreeMerge), upstreamGone(upstream: String, unmerged: Int?) }
    public let name: String
    public let tip: CommitHash
    public let reason: Reason
    public let worktree: String?
}

extension GitClient {
    /// Reads the candidates; throws only when the base, the worktree list or a repository-level read fails.
    public func cleanupCandidates() async throws(GitError) -> CleanupCandidates
}

let candidates = try await client.cleanupCandidates()
```

### Rules (the decision)

1. **Base:** detected by `baseRefs`, as the overview does. Without one, there are no merged worktrees or branches, and `unmerged` is nil.
2. **Worktrees:** the entries of `worktreeOverview(full: true)` whose hint is `remove` (merged) or `prune` (folder missing), in list order. Locked, dirty, unmerged and main entries never qualify.
3. **Branches,** from `branchTips`, in name order:
   1. **Excluded:**
      - `refs/heads/main` and `refs/heads/master`;
      - the base's own branch: the base ref itself when it's local, else `refs/heads/<the base's name without its remote>`;
      - branches whose upstream is the base ref;
      - branches checked out in a listed worktree that isn't a candidate worktree, the main worktree included.
   2. **Merged by ancestry:** listed by `mergedBranches(into: base)`.
   3. **Merged by content:** the overview's check, applied to a branch tip instead of a worktree HEAD. It uses the merge base of base and tip, the paths `changedPaths` gives from that merge base to the tip, and then `mergedByContent`.
      - A branch checked out in a candidate worktree takes that worktree's merged state.
      - The others are checked newest committer date first, 4 at a time, at most 100. The rest add to `unchecked`.
   4. **Upstream gone:** a branch that isn't merged and whose track field is `gone`. Its `unmerged` is `unmergedCount(tip:base:)` with a base, else nil.
   5. Any other branch isn't a candidate.
   6. `worktree` is the candidate worktree whose branch it is, else nil.
4. The open-session and shown-worktree rules belong to the page (step 8): GitCore lists those items like any other.

### Bridge request

`cleanupCandidates` → `{ candidates }`, where `candidates` is:

```
{ base: { ref, name, commit } | null,
  worktrees: [{ path, branch: string|null, head: string|null, reason: "merged"|"folderMissing", merged: { by: "ancestry" } | { by: "content", commit } | null }],
  branches: [{ name, tip, reason: "merged"|"upstreamGone", merged: … | null, upstream: string|null, unmerged: number|null, worktree: string|null }],
  unchecked: number }
```

`merged` has the overview's shape. A failure is the thrown error's reply.

```js
const { candidates } = await bridge.request('cleanupCandidates');
```

### Fixtures

- `ScriptedRepo` adds `abandoned` at `z`'s tip ("Work on z"), so no commit is added and the existing hashes stay.
- Its config sets `branch.abandoned.remote` to `origin` and `branch.abandoned.merge` to `refs/heads/abandoned`, which has no remote-tracking ref, so its upstream is gone.
- The commit "Work on z" gains a branch label in the log.
- Expected recorded candidates:
  - worktrees: `squashed` (merged by content) and `stale` (folder missing);
  - branches: the merged ones the recording shows (the octopus branches and `feature/a` when origin/main reaches them), `squashed`, tied to its worktree, and `abandoned` (upstream gone, 1 unmerged commit);
  - no `main`, `x`, `y` or `z`.
- The step checks this list against the recording.

## Verification

- `swift test --filter GitCommandTests`.
- `swift test --filter CleanupCandidatesTests`, on repos built with `RepoBuilder` and a local remote:
  - ancestry-merged and squash-merged branches without worktrees;
  - a merged worktree and its branch, with `worktree` set;
  - a merged branch checked out in a dirty worktree is left out;
  - main, master, the base's own branch and a branch tracking the base are left out;
  - a gone, unmerged branch with its count;
  - a gone but merged branch counts as merged;
  - an unmerged branch with a live upstream is left out;
  - a folder-missing worktree is listed, and a locked one isn't;
  - no base: only folder-missing worktrees and gone branches, with a nil count;
  - more than 100 unmerged branches: the newest 100 are checked and `unchecked` counts the rest;
  - the repository's refs and worktree list are unchanged afterwards.
- `swift test --filter BridgeRequestTests`.
- `swift run make-fixtures`, then `node --test 'web/test/**/*.test.js'` with the updated ref expectations.

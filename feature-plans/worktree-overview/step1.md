# Step 1 — One worktree's state in GitCore

## Goal

GitCore reads a live worktree's state in its own folder:
- how many paths its `git status` lists, and their newest modification time;
- given a base, its commits ahead and behind, the merge base, and the files and paths changed since the merge base;
- whether its branch is merged, by ancestry or by content.

Step 2 builds the overview from it.

## Files affected

| File | Change |
|---|---|
| `Sources/GitCore/Worktree.swift` | `Worktree` keeps HEAD, branch and lock from `worktree list` |
| `Sources/GitCore/GitCommand.swift` | Builders: commit counts between two hashes, merged candidates, candidate diffs |
| `Sources/GitCore/GitClient.swift` | The working-file component walk (`working(_:)`, `GitClient.swift:152`) is shared with the modification-time read. `runner`, `root` and `emptyTree` become internal for the extension |
| `Sources/GitCore/WorktreeState.swift` (new) | `WorktreeState`, `WorktreeComparison`, `WorktreeMerge`, `GitClient.state(of:base:full:)`, and the internal readers of status records and of raw plus numstat output |
| `Sources/RepoBuilder/RepoBuilder.swift` | Helpers: a builder for a linked worktree's folder, a squash merge, `touch` at a given date |
| `Tests/GitCoreTests/WorktreeTests.swift` | The list's new fields |
| `Tests/GitCoreTests/GitCommandTests.swift` | The new builders' arguments and input |
| `Tests/GitCoreTests/WorktreeStateTests.swift` (new) | Integration on temporary repos |

## Change surface

### `Worktree`

```swift
public struct Worktree: Sendable, Equatable {
    public let root: String
    public let isBare: Bool
    public let isPrunable: Bool
    /// HEAD's commit; nil for a bare entry or an unborn HEAD (forty or sixty-four zeros).
    public let head: CommitHash?
    /// The checked-out branch's full ref name; nil when detached or bare.
    public let branch: String?
    /// The lock's reason, empty without one; nil when not locked.
    public let locked: String?
}
```

- `init` gives the new fields nil defaults, so existing call sites (`WorktreePage.stale`, the app tests) keep compiling.
- `list(parsing:)` reads `HEAD <hash>`, `branch <ref>`, `detached` and `locked[ <reason>]`. It ignores attributes it doesn't know, as `parseWorktrees` in `web/js/parse.js:76` does, and rejects a HEAD that isn't a full hash, naming what was expected.

### Commands

Each builder is a read under the global options, and passes `--end-of-options` before revisions and `--` before paths. Paths are `RepoPath` values, read literally because of `--literal-pathspecs`.

| Builder | Command | Output the reader relies on |
|---|---|---|
| `commitCounts(head:base:)` | `rev-list --left-right --count <head>...<base>` | `<ahead>\t<behind>\n` |
| `mergedCandidates(base:mergeBase:paths:)` | `rev-list --first-parent --max-count=60 <base> ^<merge base> -- <paths>` | full hashes, newest first, one per line |
| `candidateDiffs(_:head:paths:)` | `diff-tree --stdin -r -z --raw --no-renames --no-ext-diff -- <paths>`, its input one `<candidate> <head>` line each | for each candidate that differs: its hash, NUL, then `:`-prefixed raw entries each followed by its path. Candidates without differences print nothing |

The other commands already exist: `uncommittedStatus`, `uncommittedChanges(base:)`, `changedPaths(base:head:)` and `mergeBases`. 60 lines of two 64-digit hashes take 7,800 bytes, within `GitRunner.inputLimit` (8 KiB).

### State

```swift
/// A live worktree's uncommitted paths and their newest change, and its comparison with a base when one was asked for.
public struct WorktreeState: Sendable, Equatable {
    /// The records `git status` lists: staged, unstaged, conflicted and untracked paths.
    public let uncommitted: Int
    /// The newest modification time among up to 1,000 of those paths, in seconds since 1970; nil when none exists.
    public let modified: Int?
    public let comparison: WorktreeComparison?
}

/// A worktree's HEAD and working tree against a base commit.
public struct WorktreeComparison: Sendable, Equatable {
    public let ahead: Int
    public let behind: Int
    /// The best merge base; nil for unrelated histories, which leave `files` at 0, `paths` empty and `merged` nil.
    public let mergeBase: CommitHash?
    /// The changes from the merge base to the working tree, a rename or copy counting once.
    public let files: Int
    /// Their paths, a rename's or copy's old path included, sorted and without duplicates.
    public let paths: [String]
    public let merged: WorktreeMerge?
}

public enum WorktreeMerge: Sendable, Equatable {
    /// HEAD is an ancestor of the base.
    case ancestor
    /// The newest first-parent base commit since the merge base that holds HEAD's version of every path the branch changed.
    case content(CommitHash)
}

extension GitClient {
    /// Reads a live worktree of this repository in its folder; `full` adds modification times, and a base adds the comparison.
    public func state(of worktree: Worktree, base: CommitHash?, full: Bool) async throws(GitError) -> WorktreeState
}
```

- **Without `full`:** only `status` runs. `modified` and `comparison` are nil, and `base` is ignored.
- **Failures:** the caller passes live worktrees (not bare, not prunable). Git failing in the folder, such as a folder deleted meanwhile, throws the runner's `GitError`. A status record or raw entry of an unexpected shape throws `failed`, naming what was expected.

**Example:**

```swift
let state = try await client.state(of: worktree, base: baseCommit, full: true)
```

### Rules

1. **Uncommitted:** the number of records in `status`'s NUL-separated output (`1 …`, `u …`, `? <path>`; `--no-renames` rules out `2 …`). A path is the text after a record's fixed fields: 8 for `1`, 10 for `u`, 1 for `?`. A nested repository's `? dir/` reads as `dir`.
2. **Modified:**
   - It reads the first 1,000 status paths in status's order, without following symlinks. It uses the component walk `working(_:)` uses, so a path through a symlinked folder, or outside the worktree, is skipped.
   - Absent paths (deleted files) are skipped. Folders count by their own modification time.
3. **Comparison,** only with a base and a born HEAD (a nil `head` gives no comparison):
   1. `mergeBases(base, head)` takes the first. With none, it gives the counts and nothing else.
   2. `commitCounts(head:base:)`.
   3. **Files and paths,** by the rule `range-review`'s working-tree range uses (`parseUncommitted` in `web/js/parse.js:174`, the pairing in `readChanges`, `parse.js:236`):
      - Run `uncommittedChanges(base: .commit(mergeBase))` in the worktree's folder, and keep its raw entries that have a numstat entry.
      - Among those, keep the ones whose path status lists as tracked or conflicted, or that `changedPaths(base: mergeBase, head: .commit(head))` lists.
      - Then add status's untracked paths.
4. **Merged:**
   1. When `ahead` is 0, it's `.ancestor`.
   2. Otherwise, with a merge base, let P be `changedPaths(base: mergeBase, head: .commit(head))`. With P empty or longer than 1,000 paths, it's nil.
   3. List `mergedCandidates(base:mergeBase:paths: P)`. With none, it's nil.
   4. Read `candidateDiffs(candidates, head:, paths: P)` token by token: a token starting with `:` is a raw entry, and the token after it is its path. Any other token is the hash of a candidate that differs.
   5. The first listed candidate not among them gives `.content(candidate)`. If there is none, it's nil.

## Verification

- **`WorktreeTests`:**
  - HEAD, branch, detached, locked with and without a reason, and an unborn HEAD read as nil.
  - An unknown attribute is ignored.
  - A malformed HEAD is rejected.
- **`GitCommandTests`:** each builder's exact arguments and input, and that none of them writes.
- **`WorktreeStateTests`,** on `RepoBuilder` repos with linked worktrees:
  - **Uncommitted:** staged, unstaged, conflicted and untracked paths are counted in the linked worktree's folder, while the main worktree holds different changes. A touched but unchanged file isn't counted.
  - **Modified:**
    - The newest of the paths, set with `touch(at:)`.
    - A deleted path and a path through a symlinked folder are skipped.
    - The 1,001st path is ignored.
  - **Comparison:**
    - Ahead and behind.
    - The merge base.
    - A rename counts once, with both paths.
    - A file reverted to the merge base's content is left out.
    - Untracked files are included.
    - A touched but unchanged file is left out.
    - Unrelated histories (an orphan branch's worktree) give counts without a merge base.
    - An unborn HEAD gives no comparison.
    - Without `full`, only `uncommitted` is set.
  - **Merged:**
    - A fast-forwarded branch → `.ancestor`.
    - A squash merge → `.content`. Base commits that later change the same paths still find the squash commit.
    - A squash after a concurrent base change to the same file → nil.
    - An unmerged branch → nil.
    - More than 1,000 changed paths → nil.
    - A squash older than 60 path-touching base commits → nil.
  - **Read-only:** the common dir and every worktree's git dir hold the same files with the same contents and modification times before and after.
- **Commands:** `swift test --filter WorktreeTests`, `swift test --filter GitCommandTests`, `swift test --filter WorktreeStateTests`, then `swift test`.

## Left to later steps

The base, repository-level reads (descriptions, upstreams, commit times), overlaps, hints and the bridge are step 2's.

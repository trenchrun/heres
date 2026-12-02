# Step 1 — GitCore reads

## Goal

GitCore can read everything a range needs:
- the merge bases of two commits;
- the commits of a range;
- the working tree's changes against any base commit, with the paths HEAD changed since that base.

The bridge decodes the new request shapes. Existing requests keep their outputs.

## Files affected

- `Sources/GitCore/Values.swift`: `LogScope.range`.
- `Sources/GitCore/GitCommand.swift`: the `merge-base` subcommand, `mergeBases`, the range log's revisions, `changedPaths`.
- `Sources/GitCore/GitRequest.swift`: `uncommitted` takes an optional base.
- `Sources/GitCore/GitClient.swift`: a range log to an unborn HEAD, `uncommitted` against a base with its `treeDiff` output, `mergeBases`.
- `Sources/GitCore/BridgeRequest.swift`: decoding `log` with scope `range`, and `uncommitted` with `base`.
- `Sources/RepoBuilder/RepoBuilder.swift`: `checkoutOrphan`.
- `Tests/GitCoreTests/GitCommandTests.swift`, `Tests/GitCoreTests/BridgeRequestTests.swift`, `Tests/GitCoreTests/GitClientTests.swift`: the tests below. Existing calls of `.uncommitted` become `.uncommitted(base: nil)`.

## Change surface

### Values

```swift
public enum LogScope: Sendable, Hashable {
    case all, head, ref(RefName)
    /// The commits `head`, or HEAD for nil, has and `base` hasn't.
    case range(base: CommitHash, head: CommitHash?)
}
```

### Git commands

- `Subcommand.mergeBase = "merge-base"` joins the allowed subcommands. It reads only.
- `static func mergeBases(_ a: CommitHash, _ b: CommitHash) -> GitCommand`:
  - Runs `merge-base --all --end-of-options <a> <b>` and prints one full hash per line, best first.
  - Exit codes 0 and 1 are allowed: unrelated histories exit 1 without output.
- `log(.range(base:head:), headResolves:)` keeps the log's format, `--topo-order`, cap and trailing `--`. Its revisions are `--end-of-options <head or HEAD> ^<base>`.
- `static func changedPaths(base: CommitHash, head: Parent, emptyTree: String) -> GitCommand`:
  - Runs `diff-tree -r -z --name-only --no-renames --end-of-options <base> <head commit or the empty tree>`.
  - Prints the paths that differ between the two trees, each followed by NUL. Without renames, a move lists both its paths.

```swift
let paths = try await git(.changedPaths(base: base, head: headParent, emptyTree: emptyTree))
```

### Requests

```swift
case uncommitted(base: CommitHash?)   // replaces `case uncommitted`
```

`GitClient.run`:
- **`.log(.range(base, head: nil))`:** with an unborn HEAD, returns `["log": ""]` without running `log`, as `.head` does today. Otherwise it runs the range log.
- **`.uncommitted(base: nil)`:** unchanged, returning `{head, status, diffIndex}`.
- **`.uncommitted(base: b)`:** returns `{head, status, diffIndex, treeDiff}`:
  - `head` and `status` as today;
  - `diffIndex` is `uncommittedChanges(base: .commit(b))`;
  - `treeDiff` is `changedPaths(base: b, head: HEAD's commit, or .emptyTree when HEAD is unborn)`.
  - In a treeless partial clone, the missing trees throw `contentsNotDownloaded`, as other reads do.

```swift
/// Returns the merge bases of two commits, best first, or none for unrelated histories.
public func mergeBases(_ a: CommitHash, _ b: CommitHash) async throws(GitError) -> [CommitHash]
```

- Output that isn't one full hash per line throws `.failed` with "Unexpected output from git merge-base: expected full commit hashes, one per line".

```swift
let bases = try await client.mergeBases(main, feature)   // the CLI uses bases.first and warns when there are several
```

### Bridge requests

- **`log`:**
  - `{scope: "range", base: <hash>, head?: <hash>}` decodes to `.log(.range(base:head:))`. A missing or null `head` means HEAD.
  - A missing `base` is `invalidRequest` naming `base`. A malformed `base` or `head` names that field.
  - `base` and `head` are read only for the `range` scope.
- **`uncommitted`:** `{base?: <hash>}` decodes to `.uncommitted(base:)`. A missing or null `base` means none, and a malformed one names `base`.

### RepoBuilder

```swift
/// Checks out a new branch with no commits, keeping the index and work tree; HEAD is unborn until the next commit.
public func checkoutOrphan(_ branch: String) throws
```

## Verification

Tests to add:

- **`GitCommandTests`:**
  - The arguments of `mergeBases`, and its allowed exit codes [0, 1].
  - A range log with a head and one to HEAD.
  - `changedPaths` against a commit and against the empty tree.
  - `mergeBases`, a range log and `changedPaths` join `readCommands()`, so the read-only and transport checks cover them.
  - The range log and `changedPaths` join `otherCommandsAllowOnlyExitZero`.
- **`BridgeRequestTests`:**
  - `log` with scope `range`, with and without `head`.
  - A range without `base`, and a malformed `base` or `head`, each naming its field.
  - `uncommitted` with `base`, with a null `base`, and with a malformed `base`.
- **`GitClientTests`** (integration):
  - **Merge bases:**
    - Of `feature` and `main` in the shared repo: the commit `feature` forked from.
    - Of a criss-cross merge, built as in `ScriptedRepo`'s `x` and `y`: both forks, best first, matching `git merge-base x y` for the first.
    - Of a branch and an orphan branch's commit: none.
  - **Range logs:**
    - From the shared repo's initial commit to its merge: the feature, edit and merge commits, without the initial commit.
    - To an unborn HEAD on an orphan branch: empty.
  - **`uncommitted` against an older base**, in a repo built for it: a base commit, a second commit that edits, adds and deletes files, then working-tree changes, including a file reverted to the base's content and a touched file. `diffIndex` holds the entries against the base, `treeDiff` lists exactly the paths the second commit changed, and `status` is as without a base.
  - **`theUncommittedRequestsLeaveTheIndexUntouched`** also runs the request with a base.
  - **`theUncommittedDiffsNeverRunGitLFSsFilter`** also runs `uncommittedChanges` against the commit before HEAD, and `changedPaths`.

Commands:
- `swift test --filter GitCommandTests`, `swift test --filter BridgeRequestTests` and `swift test --filter GitClientTests`, then `swift test`.
- `swift run make-fixtures` leaves `web/test/fixtures/scripted.json` unchanged, since existing requests keep their outputs. Then `node --test 'web/test/**/*.test.js'`.

## Left to later steps

- Recording ranges in the fixtures, and parsing `treeDiff`: step 2.
- `OpenTarget.base` and the CLI's use of `mergeBases`: step 4.

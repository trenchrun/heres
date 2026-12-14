# Step 1 — Recording a version in GitCore

## Goal

GitCore records a worktree's files as a Heres version: a commit under `refs/heres/versions/`, made with a temporary index. The user's index, HEAD, branches and files don't change. Nothing calls it yet, apart from the tests.

## Files affected

- `Sources/GitCore/GitCommand.swift`: the subcommands `add`, `write-tree`, `commit-tree` and `update-ref`; commands with their own environment; the new action builders; `anyCommit` leaving out `refs/heres/`.
- `Sources/GitCore/GitRunner.swift`: adds a command's own environment to the runner's.
- `Sources/GitCore/KeptVersions.swift` (new): the trigger, the record, the folder id, the message, and `recordVersion`.
- `Tests/GitCoreTests/GitCommandTests.swift`: the builders' arguments, and the boundary's list of writing commands.
- `Tests/GitCoreTests/GitRunnerTests.swift`: a command's environment reaches git, and inherited `GIT_*` variables still don't.
- `Tests/GitCoreTests/KeptVersionsTests.swift` (new): recording on temporary repositories.
- `.claude/skill-notes/tdd.md`: the boundary's list of action builders gains keeping Heres' versions (recording, deleting them, and folders' histories), the one entry later steps' builders fall under.
- `CLAUDE.md`: the GitCore line, and the rule's automatic writes.

## Change surface

**`GitCommand`**

- It gains `environment: [String: String]`, empty for every existing builder. `GitRunner` merges it over its own environment for that command. Only the recording builders set it, and only `GIT_INDEX_FILE`, `GIT_AUTHOR_DATE` and `GIT_COMMITTER_DATE`.
- `anyCommit` becomes `rev-list -n 1 --exclude=refs/heres/* --all`, so `hasCommits` keeps counting commits only.

**New action builders.** Each is `writes: true` with `actionTimeout`, and each runs with `-c core.hooksPath=/dev/null`:

| Builder | Command | Output relied on |
|---|---|---|
| `untrackedStatus(index:)` | `status --porcelain=v2 -z --untracked-files=all --ignore-submodules=all`, with `GIT_INDEX_FILE` | `? <path>` records |
| `addAll(index:, leaving out:)` | `-c core.splitIndex=false -c advice.addEmbeddedRepo=false add --all -- . [':(exclude,literal)<path>' …]`, without `--literal-pathspecs`, with `GIT_INDEX_FILE` | exit 0 |
| `writeTree(index:)` | `write-tree`, with `GIT_INDEX_FILE` | the tree's id on one line |
| `treeChanges(from:to:)` | `diff-tree -r -z --name-status --no-renames --end-of-options <tree or empty tree> <tree>` | status, NUL, path, NUL, repeated |
| `commitTree(_:parent:message:at:)` | `-c user.name=Heres -c user.email=versions@heres.invalid commit-tree --no-gpg-sign <tree> [-p <parent>] -F -`, the message on stdin, both dates as `@<seconds> +0000` | the commit's id on one line |
| `createRef(_:at:)` | `update-ref --end-of-options <ref> <commit> ""` | exit 0; fails when the ref exists |

The `status` builder writes nothing, but it reads a temporary index and runs only inside recording, so it's grouped with the action builders. Each path left out is a literal pathspec; a path that would push stdin or the argument list past its limits fails the recording, with a message naming the path.

**Types, in `KeptVersions.swift`:**

```swift
public enum VersionTrigger: String, Sendable, Codable { case settled, continuing, turn, opened }

/// A recording as the keeper asks for it.
public struct VersionRequest: Sendable, Equatable {
    public let trigger: VersionTrigger, agent: String?, at: Date, temporaryFolder: URL
}

/// A version just recorded.
public struct KeptVersion: Sendable, Equatable {
    public let hash: CommitHash, ref: RefName, tree: String, base: CommitHash?, changeCount: Int, leftOut: Int
}

public enum KeptVersions {
    public static let refPrefix = "refs/heres/versions/"
    public static let largeFileLimit = 50 << 20
    public static let recordedChanges = 50
    /// The 64-bit FNV-1a hash of a folder's RepoKey path, as 16 lowercase hex digits.
    public static func folderID(_ folder: RepoKey) -> String
}

extension GitClient {
    /// Records the worktree's files as a version; nil when they equal the version they compare with.
    public func recordVersion(_ request: VersionRequest) async throws(GitError) -> KeptVersion?
}
```

```swift
let version = try await client.recordVersion(.init(trigger: .turn, agent: "Claude", at: .now, temporaryFolder: FileManager.default.temporaryDirectory))
```

**`recordVersion`'s algorithm:**

1. Copy the worktree's index, `<gitDir>/index`, into a new file in `temporaryFolder`. Without an index file, the temporary index starts empty. The copy is deleted when recording ends, whether it succeeds or fails.
2. List the untracked files on that index. Leave out the regular files over `largeFileLimit`, measured with the existing `workingSize`.
3. Run `addAll`, then `writeTree`.
4. Find what the version compares with. That is the folder's newest version, by committer date under `refs/heres/versions/<folder id>/`, when its parent is HEAD. Otherwise it's HEAD. Otherwise (an unborn HEAD) it's the empty tree.
5. When the tree equals that one's tree, return nil.
6. Run `treeChanges` between the two trees. The message keeps the first `recordedChanges` and counts the rest.
7. Run `commitTree` with HEAD as parent, none while HEAD is unborn, then `createRef` at `refs/heres/versions/<folder id>/<hash>`.

**The message.** The subject is `Version kept by Heres`, then a blank line, then a body of one JSON line:

```json
{"heres":1,"folder":"/Users/me/Website","trigger":"turn","agent":"Claude","changes":[["M","index.html"],["A","about.html"]],"more":0,"leftOut":1}
```

The folder is the worktree's RepoKey path. A status is git's letter (`A`, `M`, `D`, `T`), and paths are as git prints them with `core.quotepath=off`.

## Verification

Write the tests first. `swift test --filter GitCommandTests`, `--filter GitRunnerTests` and `--filter KeptVersionsTests`, then `swift test`. Each test builds its own temporary repository; none touches global git config.

- **Builders:** each argument list; `writes` on each; `addAll` without `--literal-pathspecs` and with an exclusion per path; `anyCommit`'s exclusion. The boundary test's list of writing builders gains them.
- **Recording:**
  - After recording, `.git/index` is byte-for-byte unchanged, and so are HEAD, the branches, the working files and `git status`.
  - The version's tree holds modified, deleted and untracked files, and leaves out ignored ones.
  - A 51 MB untracked file is left out and counted; a tracked one isn't left out.
  - An untracked embedded repository is a gitlink, and recording succeeds.
  - A `post-index-change` hook doesn't run.
  - A second recording with no change returns nil. A change after a version compares with that version; after a new commit, it compares with HEAD.
  - An unborn HEAD gives a version with no parent.
  - An existing ref fails without a second version.
  - The message's JSON holds the fields, with more than 50 changes counted.
  - No temporary index is left behind, after success or failure.
  - The worktree's index in a linked worktree is its own `<gitDir>/index`.
  - `hasCommits` is false in an unborn repository holding a version.
- `folderID` is stable and differs for two paths.

# Step 3 — Histories of folders without git, and Start tracking

## Goal

GitCore can give a folder that isn't in a git repository a history in Heres' Application Support folder, and open that folder through it. It records versions there, and it turns the folder into a git repository that keeps them. The app and the CLI open such a folder like a repository. Opening one from the app's UI comes in step 9.

## Files affected

- `Sources/GitCore/FolderHistory.swift` (new): the histories folder, creating, finding, listing and deleting a history, the size check, and Start tracking.
- `Sources/GitCore/GitRunner.swift`: a runner that sets `GIT_DIR`.
- `Sources/GitCore/GitClient.swift`: `open` with an optional histories folder; `RepoInfo.history`.
- `Sources/GitCore/GitCommand.swift`: the builders `initHistory`, `initRepository`, `defaultBranch`, `fetchVersions`, `moveHead` and `collectGarbage`.
- `Sources/GitCore/KeptVersions.swift`: recording in a history; `gc` after pruning in one.
- `Sources/GitCore/GitError.swift`: `folderTooBig` and `folderHistoryMissing`.
- `Sources/GitCore/BridgeReply.swift`: the errors' replies; `repoInfo`'s `history`.
- `Sources/heres-cli/CLI.swift`: both `GitClient.open` calls pass the histories folder.
- `Sources/Heres/RepoWindowController.swift`: its `GitClient.open` passes the histories folder, so other worktrees' pages open the same way.
- `Tests/GitCoreTests/FolderHistoryTests.swift` (new), `Tests/GitCoreTests/GitCommandTests.swift`, `Tests/GitCoreTests/BridgeReplyTests.swift`, `Tests/CLITests/CLITests.swift`.
- `CLAUDE.md`: the GitCore and CLI lines, and the rules' writes (histories, `git init`, the fetch, `gc` only in histories).

## Change surface

**Where histories live:**

```swift
public enum FolderHistory {
    /// `Versions` in Heres' Application Support folder, beside `selection.json`.
    public static var folderURL: URL { get }
    public static let fileLimit = 20_000
    public static let byteLimit: Int64 = 2 << 30
    /// The names the history ignores besides the folder's .gitignore, written to its info/exclude.
    public static let excludes = [".DS_Store", "~$*", ".~lock.*#"]
}
```

- A folder's history is `<folderURL>/<folder id>.git`, using step 1's `folderID`.
- The history's `config` holds `core.worktree`, the folder's path.

**Contracts:**

```swift
extension FolderHistory {
    /// Creates a folder's history and records its first version; throws `folderTooBig`, deleting what it created, when the folder exceeds a limit.
    public static func create(for folder: URL, in histories: URL, runner: GitRunner, at: Date) async throws(GitError) -> GitClient
    /// The history of the folder or of the nearest folder containing it, nil without one.
    public static func find(for folder: URL, in histories: URL) -> URL?
    /// Every history in the folder, with the folder its config names.
    public static func all(in histories: URL) throws(GitError) -> [(history: URL, folder: URL)]
}

extension GitClient {
    /// Opens the repo containing a folder, or a folder's history from `histories` outside any repo.
    public static func open(_ path: URL, runner: GitRunner, histories: URL?) async throws(GitError) -> GitClient
    /// Deletes this folder's history; only for a client opened on one.
    public func deleteHistory() throws(GitError)
    /// Runs `git init` in the folder, brings the history's versions into it, deletes the history, and opens the new repository.
    public func startTracking() async throws(GitError) -> GitClient
}
```

```swift
let client = try await GitClient.open(folder, runner: runner, histories: FolderHistory.folderURL)
```

- `RepoInfo` gains `history: String`: `"git"` for a repository, `"heres"` for a history.
  - For a history, `root` is the folder, and `gitDir` and `commonDir` are the history.
  - The `repoInfo` reply gains the same field.
- `GitRunner` gains `func withGitDir(_ gitDir: URL) -> GitRunner`, which sets `GIT_DIR` for every command it runs.
- `open(_:runner:)` stays, without histories, for callers that only want repositories.

**Commands:**

| Builder | Command | Notes |
|---|---|---|
| `initHistory(folder:)` | `init --quiet`, with `GIT_DIR` on the history and `GIT_WORK_TREE` on the folder | writes `core.worktree`; nothing in the folder |
| `defaultBranch` | `config --get init.defaultBranch` | read; exit 1 when unset |
| `initRepository(branch:)` | `init --quiet --initial-branch=<branch>`, in the folder | the user's `init.defaultBranch`, else `main` |
| `fetchVersions(from:)` | `fetch --quiet --no-tags --no-write-fetch-head --no-auto-maintenance <history> refs/heres/*:refs/heres/*`, with `GIT_ALLOW_PROTOCOL=file` | in the new repository |
| `moveHead(to:)` | `update-ref --no-deref HEAD <commit>` | only in a history |
| `collectGarbage` | `-c gc.pruneExpire=now gc --auto --quiet` | only in a history; `precondition` on the client's `history` |

**The size check.** After `initHistory`, `ls-files -z --others --exclude-standard` lists the files the history would keep. More than `fileLimit` of them, more than `byteLimit` in all, or a listing that times out, throws `folderTooBig(path:)` and deletes the new history.

**Recording in a history.** `recordVersion` uses the history's own index, not a copy. The version has no parent and compares with the history's HEAD, its newest version. After `createRef`, `moveHead` points HEAD at the new version. So the index and HEAD always equal the newest version, and the uncommitted requests show the changes since it.

**After pruning** in a history, `pruneVersions` runs `collectGarbage` when it deleted any version. It never runs `collectGarbage` in a repository.

**Start tracking:**

1. Refuse when the folder already holds a `.git`, naming it.
2. Run `initRepository` with the user's default branch, else `main`.
3. Run `fetchVersions` from the history.
4. Delete the history, and open the folder as a repository.

A failure before the delete leaves the history in place; a `.git` already made stays, and the error names it. The versions keep their refs, `refs/heres/versions/<folder id>/<hash>`. The folder's path is the same, so the new repository's main worktree goes on with the same folder id.

**Errors:**

- `folderTooBig(path:)` replies with code `folderTooBig` and "“<name>” has too many files for Heres to keep versions of: over 20,000 files or 2 GB."
- `folderHistoryMissing(path:)` is thrown when an opened history is gone. It replies with code `folderHistoryMissing`.

**The CLI.** `heres`, `heres hook` and `heres mcp` open a folder with a history, and any folder inside it, as its repository, through `FolderHistory.folderURL`. A session there records the history as its common dir.

## Verification

Write the tests first. `swift test --filter FolderHistoryTests`, `--filter GitCommandTests`, `--filter BridgeReplyTests` and `--filter CLITests`; then `swift test`. Run `swift run make-fixtures`, since `repoInfo` gains a field, then `node --test 'web/test/**/*.test.js'`. Every test uses a temporary histories folder and temporary folders.

- **Creating a history:**
  - no file or folder in the user's folder changes, and none is added;
  - the history's config names the folder;
  - the excludes are in `info/exclude`;
  - the first version holds the files and leaves out `.DS_Store` and what `.gitignore` names.
- **Size:** 20,001 small files, and files over 2 GB measured with a stubbed size reader, are refused, and no history is left.
- **Opening:**
  - a folder with a history, and a folder inside it, open as its history, with `history` `"heres"`;
  - a folder without one throws `notARepository`, as today;
  - a repository opens as before, with `"git"`.
- **Recording in a history:**
  - HEAD and the index equal the newest version, and `uncommitted` lists an edit, a new file and a deletion since it;
  - an unchanged folder records nothing.
- **Pruning** in a history deletes refs and runs `gc`. In a repository, `gc` never runs; the builder's precondition is checked through its argument list's test.
- **Start tracking:**
  - the folder gains `.git` on `main`, or on the configured branch with a test-local config;
  - the versions' refs and objects are in it;
  - the history is gone;
  - a folder that already holds `.git` is refused;
  - a failed fetch leaves the history.
- **`deleteHistory`** removes it; a client for a repository refuses.
- **`FolderHistory.all`** lists each history with its folder; a history without `core.worktree` is an error naming it.
- **CLI:** `heres review` and `heres worktrees` in a subfolder of a folder with a history read that history.

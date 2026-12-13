# Step 1 — The actions in GitCore

## Goal

GitCore gets a version back, or one file, after setting changes not saved as a version yet aside. It undoes that exactly, or refuses. It saves a version as a zip or a file as a checkout writes it. Each is a typed action built only from new action builders, tested on temporary repos. Nothing in the app calls them yet.

## Files affected

| File | Change |
|---|---|
| `Sources/GitCore/VersionActions.swift` | New: the requests, question and results, and `getBack`, `undoGetBack`, `saveArchive`, `saveFile` on `GitClient` |
| `Sources/GitCore/GitCommand.swift` | Subcommands `restore` and `archive`; the action builders `restore`, `stashPush(message:path:)`, `archive`, `filteredBlob`; the read builders `ignoredPaths`, `treePaths`, `statusSnapshot` |
| `Sources/GitCore/GitRunner.swift` | `run(_:in:writingTo:)`: a command's stdout streamed to a file, with no output limit |
| `Sources/GitCore/Checkout.swift` | Bring Changes' stash helpers (finding its entry, applying and dropping it) become shared within GitCore, unchanged |
| `Tests/GitCoreTests/VersionActionsTests.swift` | New: every action, question, refusal and Undo case on temporary repos |
| `Tests/GitCoreTests/GitCommandTests.swift` | The new builders' arguments; `actionCommands()` and `readCommands()` gain them |
| `Tests/GitCoreTests/GitRunnerTests.swift` | Streaming to a file: bytes intact past the output limit, stderr and exit codes as `run` gives them |
| `CLAUDE.md` | Architecture's GitCore line and the rule's list of user actions |
| `.claude/skill-notes/tdd.md` | Must be covered, item 4: the action builders' list |

## Change surface

### Types

```swift
/// What Get back writes: every tracked file, or one path.
public enum GetBackScope: Sendable, Equatable {
    case all
    case file(RepoPath)
}

/// A Get back as the page asks for it: the HEAD it showed, the commit to take files from, the scope, and whether a Claude Code session works in the worktree.
public struct GetBackRequest: Sendable, Equatable {
    public let head: ShownHead
    public let source: CommitHash
    public let scope: GetBackScope
    public let agentSession: Bool
}

/// The confirmation asked before a Get back; false cancels it.
public struct GetBackQuestion: Sendable, Equatable {
    public let scope: GetBackScope
    /// True when the scope holds changes not saved as a version yet, untracked files included.
    public let setsAside: Bool
    public let agentSession: Bool
}

/// What Undo needs: HEAD and the scope's status right after the Get back, and its stash.
public struct UndoGetBack: Sendable, Equatable {
    public let head: CommitHash
    public let scope: GetBackScope
    public let status: String
    public let stash: CommitHash?
}

/// A finished Get back: the stash's name when changes were set aside, and what Undo needs.
public struct GetBackResult: Sendable, Equatable {
    public let stashName: String?
    public let undo: UndoGetBack
}
```

The page sends `source`. For a file the version deletes, that is the parent the page compares with. GitCore doesn't decide it.

### Callables on `GitClient`

```swift
/// Gets files back from a commit; nil when the answer cancels it; throws `failed` with the refusal or git's message.
public func getBack(_ request: GetBackRequest, ask: @Sendable (GetBackQuestion) async -> Bool) async throws(GitError) -> GetBackResult?

/// Undoes a Get back; returns what came of its stash, nil without one; throws `failed`, changing nothing, when anything changed since.
public func undoGetBack(_ undo: UndoGetBack) async throws(GitError) -> StashOutcome?

/// Writes a commit's files as a zip holding one folder, `prefix`, as a checkout writes them.
public func saveArchive(_ commit: CommitHash, prefix: String, to file: URL) async throws(GitError)

/// Writes a regular file at a commit as a checkout writes it.
public func saveFile(_ commit: CommitHash, path: RepoPath, to file: URL) async throws(GitError)
```

Example call site, in the bridge (step 2):

```swift
let result = try await client.getBack(request) { question in await self.confirm(question) }
```

### `getBack`'s order

The order is the decision:

1. **Check what the page showed.** HEAD resolves and equals `head`, with the same branch. Otherwise refuse with "HEAD moved since the page read it." An unborn HEAD is refused with "Nothing is saved here yet."
2. **Check the source.** `source` must be a commit in the repository.
   - For `.file`, the path's entry at `source` (`treeEntry`) is a regular file (`100644`, `100755`) or a symbolic link (`120000`).
   - A path absent at `source` but tracked in HEAD is removed by the restore.
   - A path in neither is refused with "<path> isn't in this version."
   - A submodule (`160000`) is refused.
3. **Refuse ignored collisions.** A path of `source` in the scope collides when it equals an entry of `ignoredPaths` or lies under one that ends in `/`. On any collision, refuse with "Ignored files are where this version writes: " and up to 5 paths, then "and <n> more" when there are more.
4. **Read the scope's status** with `statusSnapshot`. `setsAside` is true when it lists anything.
5. **Ask.** For `.all`, always. For `.file`, when `setsAside` or `agentSession`. A false answer returns nil, with nothing changed.
6. **Set aside** when `setsAside` is true:
   - Push a stash with the message "Heres: before getting back <first 7 of source>", on the scope's path for `.file`.
   - Find its entry as Bring Changes finds its own: the newest entry, new since before the push, whose subject ends with the message.
   - When the newest entry isn't it, refuse naming the message, as Bring Changes does, with nothing restored.
7. **Restore** from `source` with `--staged --worktree`, on `.` for `.all` or on the path.
   - When the restore fails, restore the scope from HEAD and apply the stash back.
   - Throw git's message, adding "Your changes are in <stash name>." when the stash had to be kept.
8. **Read the scope's status again.** Return it with HEAD and the stash's commit as `UndoGetBack`, and the stash's name.

### `undoGetBack`'s order

1. HEAD equals `undo.head`, and `statusSnapshot` of the scope equals `undo.status`.
   - Otherwise refuse with "Files changed since Heres got the version back.", adding "Your earlier changes are in <stash name>." when there is a stash.
   - A stash that no longer exists is named by its first 7 hash characters.
2. Restore the scope from HEAD with `--staged --worktree`.
3. With a stash, apply it with `--index` and drop it, returning `StashOutcome` as Bring Changes does: `.kept` names the stash and git's message when applying conflicts or the entry is gone.

### Saving

- **`saveArchive`.**
  - `prefix` is one path component: not empty, not `.` or `..`, without `/` or NUL. Anything else is refused with `invalidRequest`.
  - It writes to a temporary file beside `file`, then moves it over `file` once git succeeds. On failure the temporary file is removed and `file` is left as it was.
- **`saveFile`.**
  - The path's entry at the commit must be a regular file. Anything else is refused with "<path> isn't a file in this version."
  - The blob's filtered bytes stream to a temporary file beside `file`, then replace it, as `saveArchive` does.

### Commands the code runs

Every new action builder has `writes: true` and `actionTimeout`. So transports are allowed: a partial clone fetches missing objects from its promisor remote, and Git LFS's filter runs. The read builders run as reads.

| Builder | Command | Decisions | Output relied on |
|---|---|---|---|
| `restore(from:path:)` (action) | `git restore --source=<commit> --staged --worktree -- <path or .>` | default no-overlay mode; `.` from the worktree's top level for the whole tree, since `:/` matches nothing under `--literal-pathspecs` | exit 0 |
| `stashPush(message:path:)` (action) | `git stash push --include-untracked --quiet --message=<m> -- <path>` | keeps `--literal-pathspecs`, which a single path works with; the whole tree keeps the existing `stashPush(message:)` | exit 0; "No local changes to save" also exits 0, found by the entry check |
| `archive(_:prefix:to:)` (action) | `git archive --format=zip --prefix=<prefix>/ --output=<file> <commit>` | attributes from the commit; smudge filters run | exit 0 |
| `filteredBlob(_:path:)` (action) | `git cat-file --filters <commit>:<path>` | the path's filters, Git LFS's included | stdout: the bytes, streamed to the file |
| `ignoredPaths` (read) | `git ls-files -z --others --ignored --exclude-standard --directory` | `--directory`: an ignored folder is one entry ending in `/` | NUL-ended paths |
| `treePaths(_:)` (read) | `git ls-tree -r -z --name-only <commit>`, with `-- <path>` for one file | — | NUL-ended paths |
| `statusSnapshot(path:)` (read) | `git status --porcelain=v2 -z --untracked-files=all`, with `-- <path>` for one file, with optional locks off as `uncommittedStatus` runs | the whole output is compared as it is, never parsed | the raw stdout |

`--end-of-options` goes before revisions and paths wherever the subcommand takes it, as the existing builders place it.

### `GitRunner`

```swift
/// Runs a command like `run`, writing stdout to `file` with no output limit; stderr and exit codes as `run` handles them.
public func run(_ command: GitCommand, in directory: URL, writingTo file: URL) async throws(GitError)
```

The file is created or truncated. A command that fails leaves what it wrote, and the caller removes it.

### Decision docs

- **`CLAUDE.md`, Architecture, GitCore:** "the user's Fetch, Pull, Download, Switch, New Branch, Remove and Clean Up actions" becomes "the user's Fetch, Pull, Download, Switch, New Branch, Remove, Clean Up, Get back with its Undo, and Save a copy actions".
- **`CLAUDE.md`, Rules, the exceptions:** after Clean Up, add:
  - "Get back stashes the changes in its scope, untracked files included, with a message it finds the stash by, then restores the index and working files from a commit, every tracked file or one path, removing tracked files the commit lacks. It refuses when ignored files are where the commit writes."
  - "Its Undo, only while the scope's status and HEAD are as Get back left them, restores the scope from HEAD and applies and drops the stash, keeping it when applying conflicts."
  - "Save a copy writes a commit's files as a zip, or one file, through git's filters to a file the user picked, outside the repository; it may fetch a partial clone's missing objects."

  In the paragraph on when the actions run, these run only from a button or a menu item. Approving the plan approved these edits.
- **`.claude/skill-notes/tdd.md`, item 4:** the action builders' list gains "restoring from a commit, saving a version or a file".

## Verification

Tests first, at these levels:

- **`GitCommandTests`** (unit):
  - each new builder's full arguments;
  - `writes` and the action timeout on the action builders and not on the reads, through `actionCommands()` and `readCommands()`;
  - a path that starts with `-` stays after `--end-of-options` or `--`.
- **`GitRunnerTests`:** streaming 25 MiB of a blob writes every byte. Failing exit codes and stderr come back as `run` gives them.
- **`VersionActionsTests`** (integration, on repos built with `RepoBuilder`, shared where a test doesn't change it):
  - the whole tree with nothing to set aside: files changed, added and removed to match; the index equal to the source's tree; HEAD unchanged; no stash; asked once, with `setsAside` false;
  - the whole tree with a staged change, an unstaged change and an untracked file: all three in the stash, named by its message; Undo brings each back as it was, staged as staged, and drops the stash;
  - a file with no changes and no session: not asked. With a change in it: asked, and only that path is stashed, while another file's change stays;
  - a file the source lacks but HEAD tracks: removed. A path in neither: refused;
  - a submodule entry refused, and a symbolic link restored;
  - an ignored file at a path the source tracks: refused, naming it, with nothing changed. The same under an ignored folder. Six collisions list 5 and "and 1 more";
  - HEAD moved since the page read it, or an unborn HEAD: refused;
  - a declined question: nothing changed, no stash;
  - another stash pushed in between (simulated as Bring Changes' test does): refused before restoring;
  - Undo after a file is edited, after an untracked file appears, or after HEAD moves: refused naming the stash, with nothing changed;
  - Undo whose stash conflicts: `.kept` with the stash's name;
  - Undo with no stash: the scope back at HEAD;
  - `saveArchive`: the zip holds `<prefix>/` and the files, with a test smudge filter's output, read back with `/usr/bin/unzip -Z1` and `unzip -p`. A bad prefix is refused. A failing archive leaves an existing destination unchanged;
  - `saveFile`: the filtered bytes; a binary file intact; a folder or submodule refused.
- Commands: `swift test --filter VersionActionsTests`, `swift test --filter GitCommandTests`, `swift test --filter GitRunnerTests`, then `swift test`.

## Left to later steps

- The bridge, the sheets and the Save panel: step 2.
- What the page sends as `source` for a deleted file: step 4.

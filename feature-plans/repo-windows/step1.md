# Step 1 — The worktree list, nested worktrees and working-tree names

## Goal

GitCore reads the repository's worktree list for the app. A window ignores working-tree events under other worktrees nested in its folder, and shows the repository's name as its title. Code that means the working tree stops saying "worktree".

## Files affected

- `Sources/GitCore/Worktree.swift` (new): `Worktree`, its parsing and `repositoryName`.
- `Sources/GitCore/GitClient.swift`: `worktrees()`.
- `Sources/GitCore/RefreshFilter.swift`: `isWorktreeChange` becomes `isWorkingTreeChange`, which takes the other worktrees' top levels.
- `Sources/Heres/RepoWatcher.swift`: working-tree names, and `otherWorktrees`.
- `Sources/Heres/Bridge.swift`: the `worktree` event becomes `workingTree`.
- `Sources/Heres/RepoWindowController.swift`: reads the worktree list; sets the watcher's other worktrees and the title.
- `web/js/main.js`: handles `workingTree`.
- `web/js/bridge.js`: the mock agent sends `workingTree`; `WORKTREE_KINDS` becomes `WORKING_TREE_KINDS`.
- `Tests/GitCoreTests/WorktreeTests.swift` (new), `Tests/GitCoreTests/GitClientTests.swift`, `Tests/GitCoreTests/RefreshFilterTests.swift`, `web/test/bridge.test.js`.

## Change surface

### The worktree list

```swift
/// One entry of `git worktree list`: its top level, and whether it is a bare main entry or prunable, its folder gone.
public struct Worktree: Sendable, Equatable {
    public let root: String
    public let isBare: Bool
    public let isPrunable: Bool
    public init(root: String, isBare: Bool = false, isPrunable: Bool = false)
}

extension Worktree {
    /// Reads `worktree list --porcelain -z`, the main worktree first; throws `failed` naming what was expected.
    public static func list(parsing output: String) throws(GitError) -> [Worktree]
    /// The repository's name: the main worktree's folder name, without `.git` for a bare main entry; `fallback` for no worktrees.
    public static func repositoryName(_ worktrees: [Worktree], fallback: String) -> String
}

extension GitClient {
    /// The repo's worktrees, as `worktree list` gives them.
    public func worktrees() async throws(GitError) -> [Worktree]
}
```

- **Why Swift parses it:** the app needs these three fields itself, for the watcher here and for step 2's window. This falls under the parsing rule's exception for repo info the app needs. The page keeps `parseWorktrees` for its labels.
- **`worktrees()`** runs `GitCommand.worktrees`, the command the `refs` request already runs, and parses its output.
- **Parsing:**
  - Lines end with NUL, and an empty line ends each record. Empty output is no worktrees.
  - Each record starts with `worktree <path>`, an absolute path.
  - `bare` sets `isBare`. `prunable` and `prunable <reason>` set `isPrunable`.
  - Every other line is ignored (`HEAD`, `branch`, `detached`, `locked`, and attributes git may add).
  - Rejections, each as `.failed(exitCode: 0, stderr: "Unexpected output from git worktree list: expected …")` naming what was expected, as `GitClient.open` reports `rev-parse` output:
    - output that doesn't end with a record's empty line;
    - a record whose first line isn't `worktree ` followed by an absolute path.
- **`repositoryName`:**
  - It uses the first worktree's last path component.
  - A bare entry drops a trailing `.git` when something remains: `project.git` gives `project`, and `.git` stays `.git`.
  - An empty list gives `fallback`.

```swift
let worktrees = try await client.worktrees()
window.title = Worktree.repositoryName(worktrees, fallback: client.repo.name)
```

### The working-tree filter

```swift
/// True for a path under `root` outside the git dirs and outside any of `others` inside `root`, or for a git dir's `index`.
public static func isWorkingTreeChange(eventPath: String, root: String, gitDirs: [String], others: [String] = []) -> Bool
```

- `others` are the other worktrees' top levels. Only those inside `root` exclude paths: their folder and everything under it.
- An entry not inside `root` excludes nothing. Examples: the main worktree, seen from a worktree nested in it, and a sibling folder.
- Folders compare by whole path components: `/r/.claude/worktrees/a` doesn't exclude `/r/.claude/worktrees/ab/x`.
- Otherwise the rule is `isWorktreeChange`'s, renamed.

### Names

- **`RepoWatcher`:**
  - `init(root:gitDirs:onRefsChange:onWorkingTreeChange:)`.
  - `worktreeInterval`, `pendingWorktree` and `worktreeDeadline` take working-tree names.
  - `var otherWorktrees: [String]` holds the other worktrees' top levels. It's settable while the stream runs, and the watcher passes it to the filter as `others`.
- **`Bridge.Event.worktree`** becomes `.workingTree`, with the payload `{ type: 'workingTree' }`.
  - The page handles it as it handled `worktree`.
  - The mock agent's edit sends it.
  - `bridge.js`'s `WORKTREE_KINDS` becomes `WORKING_TREE_KINDS`.

### The window

- `RepoWindowController` reads `client.worktrees()` when it opens, on each ref change (beside the refresh it sends the page), and when its window becomes key.
- **After each read:**
  - The watcher's `otherWorktrees` becomes the listed top levels except the window's own (compared as `RepoKey`).
  - The title becomes `Worktree.repositoryName(list, fallback: repo.name)`.
  - The subtitle stays the window's top level.
- **A failed read** keeps the previous values and is logged with `NSLog`, naming the repo. The page shows git's error from its own `refs` request.

## Verification

Tests first, per the `tdd` skill. `swift test` and `node --test 'web/test/**/*.test.js'` pass. No GitCore command's output changes, so the fixtures stay as they are.

**`WorktreeTests` (new):**
- Parsing these synthetic records:
  - the main worktree on a branch;
  - a linked worktree on a branch;
  - a detached HEAD;
  - `locked` with and without a reason;
  - `prunable` with and without a reason;
  - a bare main entry;
  - an unborn HEAD of forty zeros;
  - an unknown attribute, which is ignored;
  - empty output, which gives `[]`.
- Each rejection: output missing its last empty line; a record starting with `HEAD …`; `worktree repo`, a relative path.
- `repositoryName`:
  - `/work/gitview` gives `gitview`;
  - a bare `/work/project.git` gives `project`, and a bare `/work/project` gives `project`;
  - an empty list gives the fallback.

**`GitClientTests`:** `worktrees()` on the shape `refsListTheMainWorktreeFirstThenEachLinkedOneWithItsHeadLockAndPrunability` builds. The main worktree comes first, then `side`, `detached`, `locked` and `gone`, each at its canonical folder. Only `gone` is prunable, and none is bare.

**`RefreshFilterTests`:** the existing cases move to `isWorkingTreeChange` unchanged. New cases:
- With `others` `["/work/repo/.claude/worktrees/a"]`:
  - `/work/repo/.claude/worktrees/a/x.txt` and the folder itself aren't changes;
  - `/work/repo/.claude/worktrees/ab/x.txt` is;
  - `/work/repo/.git/index` still is.
- With root `/work/repo/.claude/worktrees/a` and `others` `["/work/repo"]`, the worktree's own files are changes.
- A sibling `/work/side` in `others` leaves `/work/repo/a.txt` a change.

**`bridge.test.js`:** the two mock agent tests wait for `workingTree`, and the first lists it in `events`.

There's no launch in this step: step 2's launch shows the title.

## Tests retired or changed

None retired. `RefreshFilterTests` calls the renamed function, and `bridge.test.js` waits for the renamed event; the behaviour they check is unchanged.

## Left out

Windows per repository, and reading the list when switching worktrees: step 2.

# Step 4: The app — live refresh of the working tree, the menu command, and opening the mode from a URL

## Goal

The app sends the page a `worktree` event when the working tree or the index changes. View ▸ Toggle Uncommitted Changes (⌘U) toggles the mode. A `heres://open` URL with `uncommitted=1` opens the mode on a file and its lines.

## Files affected

- `Sources/GitCore/RefreshFilter.swift`: the working-tree rule for event paths.
- `Tests/GitCoreTests/RefreshFilterTests.swift`: its cases.
- `Sources/Heres/RepoWatcher.swift`: also watches the work tree root; separate callbacks for refs and working-tree changes, with the working tree's pacing.
- `Sources/Heres/RepoWindowController.swift`: watches the root, sends `worktree`, the toggle action, navigation to any target.
- `Sources/Heres/Bridge.swift`: the `worktree` and `toggleUncommitted` events; the pending navigation holds a target.
- `Sources/Heres/MainMenu.swift`: View ▸ Toggle Uncommitted Changes (⌘U), after Toggle Side-by-Side Diff.
- `Sources/Heres/AppDelegate.swift`: routes uncommitted targets.
- `Sources/GitCore/OpenTarget.swift`: `uncommitted`.
- `Tests/GitCoreTests/OpenTargetTests.swift`: reading, writing and rejections.
- `Sources/GitCore/BridgeReply.swift`: the navigation reply for either target.
- `Tests/GitCoreTests/BridgeReplyTests.swift`: its shapes.
- `web/js/main.js`: opening the mode on a navigation target; the `toggleUncommitted` command.
- `web/js/bridge.js`: the mock's `?navigate=uncommitted`.
- `web/test/bridge.test.js`: mock navigation to the uncommitted changes.

## Change surface

### Event filter

```swift
/// True for a path under the work tree's root outside the git dirs, or a git dir's `index`, except `.lock` files.
public static func isWorktreeChange(eventPath: String, root: String, gitDirs: [String]) -> Bool

if RefreshFilter.isWorktreeChange(eventPath: path, root: repo.root, gitDirs: gitDirs) { … }
```

`shouldRefresh` keeps today's rule for refs.

A path is matched against folder prefixes ending in `/`, so `/repo-old/x` isn't under `/repo`. In a linked worktree, the git dir lies outside the root, and its `index` still counts.

### Watcher

- FSEvents covers the root and the git dirs, with file events, in one stream or two.
- **Refs:** changes keep today's 300 ms trailing debounce and `refresh` event.
- **Working tree:** changes call back 300 ms after the last one, and at least every 2 seconds while they continue.
- **Dropped events:** a `MustScanSubDirs` flag calls both back.
- **Failure:** if FSEvents refuses the root, the existing alert names it with the git dirs.

### Bridge events

| Swift `Event` | Payload |
|---|---|
| `.worktree` | `{type: "worktree"}` |
| `.toggleUncommitted` | `{type: "command", name: "toggleUncommitted"}` |

The menu item's action on `RepoWindowController` sends `.toggleUncommitted`, as Toggle Side-by-Side Diff sends its command.

### `OpenTarget`

```swift
/// Whether Heres shows the uncommitted changes, in place of a commit.
public let uncommitted: Bool

public init(folder: URL, commit: CommitHash?, uncommitted: Bool = false, file: RepoPath?, lines: LineRange? = nil, background: Bool = false) throws(GitError)
```

- **URL parameter:** `uncommitted`, whose only value is `1`; any other value is rejected with "expected 1".
- **Exclusive with `commit`:** both together throw `invalidRequest(field: "uncommitted", reason: "can't be used with a commit")`.
- **`file`:** requires a commit or `uncommitted`, with the reason "requires a commit or uncommitted".
- **Lines:** they require a file, as today.
- **`url`:** writes `uncommitted=1` after `repo`.
- **Older apps:** an app without this parameter rejects it as unsupported, as it rejects any unknown parameter.

### Navigation reply

`takeNavigation` returns `{commit, file?, lines?}` for a commit and `{uncommitted: true, file?, lines?}` for the uncommitted changes, or `{}` when nothing is pending.

```swift
/// The `takeNavigation` target: `{ commit, file?, lines? }` or `{ uncommitted: true, file?, lines? }`.
public static func navigation(_ target: OpenTarget) -> BridgeReply
```

The bridge keeps the pending `OpenTarget`. `RepoWindowController` navigates to a target that has a commit or `uncommitted`, and `AppDelegate` calls it for either.

### Page navigation (`main.js`)

A target with `uncommitted`:
1. Turns the mode on, then waits for the next `uncommitted` load.
2. With no changes, the notice reads "There are no uncommitted changes."
3. With a file, it selects the file by new or old path. When the file isn't among the changes, the notice reads "`<file>` has no uncommitted changes."
4. With lines, it selects them once that file's diff shows, with the existing line notices and the Show diff gate. A pending line target matches the mode instead of a commit hash, and is dropped when another file or commit shows first.
5. The log, its scope and its search don't change.

### Mock bridge

`?navigate=uncommitted[&file=<path>[&lines=<n>[-<m>]][&side=old]]` replies `{uncommitted: true, file?, lines?}` once, validating lines and side as for commits.

## Verification

- `swift test`, tests first:
  - **`RefreshFilterTests`:**
    - Worktree changes: a file under the root, a nested folder, `<gitDir>/index`, a linked worktree's `index` outside the root.
    - Not worktree changes: `<gitDir>/objects/…`, `<gitDir>/refs/…`, `index.lock`, a sibling folder sharing the root's prefix.
  - **`OpenTargetTests`:**
    - `uncommitted=1` read and written, with a file, lines and background.
    - Rejected: `uncommitted=0`; `uncommitted` with `commit`; `file` without either.
    - The existing "requires a commit" expectations are updated to the new reason.
  - **`BridgeReplyTests`:** both navigation shapes.
- `node --test 'web/test/**/*.test.js'`: mock navigation to the uncommitted changes, with and without a file and lines, and an invalid side.
- Mock-mode review in Safari:
  - `?mock&navigate=uncommitted`: the mode turns on.
  - `?mock&navigate=uncommitted&file=<recorded edit>&lines=<its changed lines>`: the file and lines are selected; with `&side=old`, numbered in HEAD.
  - `?mock&clean&navigate=uncommitted`: the "no uncommitted changes" notice.
  - `?mock&navigate=uncommitted&file=README.md`: the file notice.
- `scripts/build.sh`, then these launches, asked first, on a scratch repo outside this checkout:
  1. **⌘U:** toggles the mode with focus in the log, in the diff and in the search field. If the search field swallows it, handle it in the page as ⌘↩ is handled, and say so.
  2. **Live edits:** with the mode on, editing a file in a terminal updates the count and its diff within a second, keeping the diff's scroll position.
  3. **Staging and committing:** `git add` of a new file shows its counts. `git commit -a` with Follow HEAD off keeps the mode on, which shows what's left. With Follow HEAD on, a commit selects the new commit, and the next edit turns the mode back on.
  4. **The URL:** `open 'heres://open?repo=<repo>&uncommitted=1&file=<file>&lines=2-3'` opens the mode with the lines selected. With `&background=1` and Heres behind another app, it updates without coming forward.
  5. **The index:** `shasum .git/index` is unchanged after several refreshes with a stat-dirty file (`touch` an unchanged tracked file).
  6. **A busy ignored folder:** with a shell loop rewriting a file in an ignored folder every 50 ms, Heres' CPU stays low in Activity Monitor.

## Left to later steps

`heres diff`, the skill and docs (step 5).

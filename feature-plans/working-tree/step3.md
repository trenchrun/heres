# Step 3: The uncommitted changes mode in the page

## Goal

A toolbar toggle shows the uncommitted changes in the details, files and diff panes, kept current on each refresh and `worktree` event. The log keeps its selection, drawn as inactive. Follow HEAD follows the changes, and the selection report and Send carry `uncommitted`.

## Files affected

- `web/index.html`: the Uncommitted toggle in the toolbar, after Follow HEAD.
- `web/css/app.css`: the toggle and its badge and warning, the inactive log selection, the untracked, repository and conflict markers in the files pane.
- `web/js/log-view.js`: an inactive selection, and an `onChoose` callback.
- `web/js/details-view.js`: the uncommitted summary.
- `web/js/files-view.js`: the uncommitted changes' tree.
- `web/js/diff-view.js`: an in-place redraw, and the `repository` state.
- `web/js/main.js`: the mode, its loads, Follow HEAD, the report and Send, the `worktree` event.
- `Sources/GitCore/SelectionSnapshot.swift`: `uncommitted` in `SelectionReport`.
- `Tests/GitCoreTests/SelectionSnapshotTests.swift`: its coding and validation.

## Change surface

### Log view

```js
/** …; `onChoose` gets the hash of a row the user picks by click or key, even the selected one, after any `onSelect`. */
export function createLogView(root, { onSelect = () => {}, onChoose = () => {} } = {})
```

| Member | Behaviour |
|---|---|
| `setInactive(inactive)` | Draws the selected row as an unfocused selection while `inactive`, focused or not. `setData` and `select` keep the flag. |

A key that doesn't move the selection, such as ↑ on the first row, doesn't call `onChoose`.

### Details view

| Member | Behaviour |
|---|---|
| `setUncommitted({ base, counts })` | Shows the heading "Uncommitted changes" and `uncommittedSummary`'s two lines, with no hash, people, message or parents. |

`clear`, `showLoading` and `showError` serve the mode too.

### Files view

| Member | Behaviour |
|---|---|
| `setUncommitted(changes, base, preferred = null)` | Shows the changes' tree without the parent selector. It selects `preferred` (by new or old path), else the previously selected path, else the first file, and returns false when `preferred` isn't among them, as `setChanges` does. `onSelectFile` gets the change and `base`: HEAD's hash or `"empty"`. With no changes, it shows "No uncommitted changes" and reports no file. A call with the same paths keeps the scroll position and the collapsed folders. |

Rows:
- untracked: status `A` titled "Added, untracked", and "untracked" in place of counts;
- repository: status `A`, and "repository" in place of counts;
- conflicted: status `U` titled "Conflicted", with its counts.

### Diff view

| Member | Behaviour |
|---|---|
| `update(change, file, result)` | Redraws the shown file in place. It keeps the body's scroll position, and a large diff the user showed stays shown. A text selection is dropped and reported as no lines. |
| `show(change, null, { state: 'repository' })` | The state "Repository inside the working tree", with the detail "Heres doesn't show its files." |

### Toolbar toggle

A button labelled Uncommitted, with `aria-pressed` set while the mode is on. It shows `toggleState`'s badge, its title as the tooltip, and a warning mark when `warning`.

### Page behaviour (`main.js`)

- **Loads.** `uncommitted` loads at start, on every `refresh` event (with the history, not after it) and on every `worktree` event, through `latest`, whether or not the mode is on. Each load updates the toggle. A failure keeps the previous changes and sets the warning.
- **Turning the mode on** (the toggle, or the `toggleUncommitted` command event): `log.setInactive(true)`. The details pane shows the summary (the branch from the refs), and the files pane the changes, with the first file's diff.
- **Turning the mode off:**
  - With the toggle or the command: `log.setInactive(false)`, and the log's selected commit shows again.
  - With `onChoose` from the log: the chosen commit shows.
  - While the mode is on, `onSelect` from the log's own reloads changes nothing in the panes.
- **Diffs in the mode:**
  - A tracked change requests `uncommittedDiff {parent: head ?? 'empty', path, oldPath}` and `blobs {ids: uncommittedBlobIds(change)}`.
  - An untracked change requests `untrackedDiff {path}`.
  - A repository shows its state without a request.
  - Classification takes `parseWorking`'s result as the new side.
- **Each load in the mode:**
  - The files pane updates when the outputs differ from the last ones.
  - The shown file's diff loads again even when they don't, since a file can change without its counts changing. It redraws with `update` only when the patch or `working` changed.
  - A selected file that is gone selects the first one.
  - The panes show "No uncommitted changes" when none are left.
  - In the mode, a failed load shows its message in the files pane.
- **Follow HEAD:**
  - When `followTarget` selects a new HEAD, the mode turns off.
  - After each `uncommitted` load, `followUncommitted` turns it on. Its inputs: `enabled` is the Follow HEAD checkbox, `count` and `previousCount` the change counts of this load and the last, `selected` the log's selection, `head` the refs' HEAD.
- **Report:**
  - In the mode, the report is `{commit: null, parent: head ?? 'empty', uncommitted: true, file, lines, truncated}`.
  - For a commit, it is today's report with `uncommitted: false`. `NO_SELECTION` gains `uncommitted: false`.
  - Selected lines come from the shown patch as for commits: `new` numbered in the working tree, `old` in HEAD.
- **Send:**
  - In the mode, it sends the mode's report.
  - With neither a commit nor the mode, its notice reads "Select a commit or turn on Uncommitted to send it to your agent."
- **When a window opens:** the mode is off.

### `SelectionReport`

```swift
/// Whether the report is of the uncommitted changes, compared with `parent`; false for a commit.
public let uncommitted: Bool
```

- Read from the params' `uncommitted`; absent is false, as in files written by an older app.
- `true` with a `commit` throws `invalidRequest(field: "uncommitted", reason: "can't be true with a commit")`.
- Always encoded, so `heres selection`, `--wait` and the hook print it. `prefix(lines:)` keeps it.
- The state file stays version 1.

## Verification

- `swift test`, tests first, in `SelectionSnapshotTests`:
  - a report with `uncommitted` true and one with false round-trip;
  - a window without the key decodes as false;
  - `true` with a commit is rejected, naming the field;
  - `printed` and `json(within:)` keep the field.
- `node --test 'web/test/**/*.test.js'` still passes. The page's decisions were tested in step 2.
- Mock-mode review in Safari: `scripts/dev.sh`, then the printed URL with `?mock`, in both diff layouts.
  - **The toggle:**
    - Its badge counts the scripted repo's changes.
    - Turning it on draws the log's selection as inactive. The details show "Compared with HEAD … on main" and the counts; the files pane shows the tree with the untracked, repository and `U` markers.
  - **Each recorded change shows its state:**
    - the word edit and the doubly edited file as text;
    - the move as a rename;
    - the deletions;
    - the mode change as mode only;
    - the PNG as binary, HEAD's size → the working size;
    - `models/hull.lfs.bin` as an LFS object with both oids;
    - the conflict, markers included;
    - the untracked text as added;
    - the untracked NUL file as a binary added with its size;
    - the empty file as an empty file added;
    - the long untracked file behind Show diff;
    - the symlink as a one-line added file;
    - the repository's state.
  - **Leaving the mode:** clicking a commit, including the inactive selected one, leaves the mode on that commit. The toggle leaves it on the commit that was selected.
  - **Live loads:** `heres.onEvent({type: 'worktree'})` in the console, with a long diff scrolled and the long untracked file shown, keeps the scroll position and the shown diff.
  - **Report and Send:**
    - Selecting lines in the mode sets `heres.lastSelection` with `uncommitted: true` and `commit: null`.
    - ⌘↩ sets `heres.lastSent` the same way.
    - Back on a commit, `uncommitted` is false.
  - **Overrides:**
    - `?mock&clean`: no badge, and the mode shows "No uncommitted changes".
    - `?mock&uncommittedError`: the toggle's warning with the timeout message in its tooltip, and the message in the files pane in the mode.
  - **Focus:** ↑ and ↓ in the log still move through commits after the mode, and turning the mode on and off leaves focus in the log.

## Left to later steps

The app sending `worktree` and `toggleUncommitted`, and opening the mode from a URL (step 4). `heres diff` and the docs (step 5).

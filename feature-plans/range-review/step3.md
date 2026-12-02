# Step 3 — The range in the page

## Goal

The window shows a range taken from `takeNavigation`:
- the range in the toolbar;
- the range's commits in the log;
- its combined changes in the details, files and diff panes, for commit ranges and working-tree ranges alike.

The user can step through the commits and close the range. The report and Send say when they describe a range.

## Files affected

- `web/js/main.js`: range state, targets, the range log, the combined changes, the toolbar's range, closing, Follow HEAD, Download, line targets, the report's `range`.
- `web/js/log-view.js`: the text an empty log shows.
- `web/js/details-view.js`: the range summary state.
- `web/js/files-view.js`: `setUncommitted` becomes `setCompared`, for any fixed base.
- `web/index.html`, `web/css/app.css`: the toolbar's range control.
- `Sources/GitCore/SelectionSnapshot.swift`: `SelectionReport.range`.
- `Tests/GitCoreTests/SelectionSnapshotTests.swift`: the report's `range`; the updated encoding test below.
- `Tests/CLITests/CLITests.swift`: the updated printing test below.

## Change surface

### `SelectionReport`

```swift
/// Whether the report is of a range's combined changes: from `parent` to `commit`, or to the working tree when `uncommitted`.
public let range: Bool
```

- `range` is an optional boolean in the params; absent, as in older files, it reads as false. It is always encoded, beside `uncommitted`, and `prefix(lines:)` keeps it.
- Validation, with `invalidRequest` naming `range`:
  - `range` true needs `parent` to be a commit: not `"empty"` and not null.
  - It also needs a `commit`, or `uncommitted` true.
  - A non-boolean `range` fails as other booleans do.

### Views

- **Log** (`setData`): takes `emptyText`, the text an empty log shows. Its default stays "No commits yet". The page passes "No commits in this range" while a range is open.
- **Details:** `setRange({ ends, counts })` shows the heading "Range" and `rangeSummary`'s two lines. It leaves the pane as it is when the same summary shows again, as `setUncommitted` does.
- **Files:** `setCompared(changes, base, { emptyText, preferred })` replaces `setUncommitted(changes, base, preferred)`. The Uncommitted mode calls it with "No uncommitted changes", and both kinds of range with "No changes in this range".
  - It shows changes against a fixed base without a parent selector.
  - A later call with the same base keeps the scroll position, collapsed folders and selected file. The Download state (`showDownload`) serves a range's combined changes unchanged.
- **Toolbar range control:** three states.
  - With no range, it is hidden and the branch selector shows.
  - With a range open, it replaces the branch selector. It shows `rangeToggle`'s label, badge and tooltip, and a close button.
  - Its toggle is pressed while the combined changes show. The toggle and the close button take no focus, so the log keeps it, as the Uncommitted toggle does.

### Page behaviour (`main.js`)

The window shows one of three things: a commit, the uncommitted changes, or the open range's combined changes. A range is `{base, head}`, with `head` null for a working-tree range.

1. **Targets.**
   - A `takeNavigation` target with `base` opens that range and replaces an open one: `{commit, base}` opens a commit range, `{uncommitted: true, base}` a working-tree range.
     - The range control replaces the branch selector, and the log reloads with the range.
     - The combined changes show, selecting the target's file and lines when given. Notices: "The range has no changes.", "`<file>` isn't changed in this range.", and today's notices for lines.
   - A target without `base` closes an open range first (8), then goes on as today.
2. **The range's log.**
   - While a range is open, every history load (start, ⌘R, a refs change, focus) requests `log {scope: "range", base, head}`, without `head` for a working-tree range, in place of the branch scope's log.
   - The refs and tracking loads are unchanged, and so is the saved branch scope.
   - The toggle's badge counts the log's commits. The search field filters the range's commits as it filters any log.
3. **A commit range's combined changes:**
   - Details: `rangeSummary`, redrawn when the log or refs reload.
   - Files: `changes {hash: head, parent: base}`.
   - Diff: `fileDiff {hash: head, parent: base, path, oldPath?}` with `blobs`, as for a commit.
   - The changes load when the view shows and don't reload on refresh, since the ends are fixed.
   - On `contentsNotDownloaded`, the files pane offers Download for `{hash: head, parent: base}`. It reloads the combined changes if they still show, as for a commit.
4. **A working-tree range's combined changes:**
   - Files: `uncommitted {base}`, parsed with its `treeDiff`.
   - Diff: `uncommittedDiff {parent: base, path, oldPath?}`, or `untrackedDiff` for an untracked file.
   - While they show, they reload on `worktree` and `refresh` events and keep the selected file, scroll and shown diff, as the Uncommitted mode does. A failed load shows its message as the Uncommitted mode does.
   - They load only while shown. The Uncommitted toggle's count keeps loading `uncommitted` without a base, as today.
5. **Choosing a commit** in the log, by click or key, shows that commit and keeps the range open, with the toggle unpressed.
   - Clicking the unpressed toggle shows the combined changes.
   - Clicking it pressed shows the log's selected commit.
6. **The Uncommitted toggle and ⌘U** behave as today with a range open, and the range toggle shows as unpressed. The range toggle turns the Uncommitted mode off and shows the combined changes.
7. **Follow HEAD:**
   - `followTarget` gets `rangeShown` while the combined changes show.
   - `followUncommitted` gets `mode: true` while the combined changes show, so it holds still as it does in the Uncommitted mode.
8. **Closing** hides the range control and shows the branch selector. The log reloads with the saved scope, keeping its selected commit when that scope has it.
   - If the combined changes showed, the log's selected commit shows.
   - If the Uncommitted mode was on, it stays on.
9. **Report and Send:**
   - While a commit range's combined changes show: `{commit: head, parent: base, uncommitted: false, range: true}`.
   - While a working-tree range's show: `{commit: null, parent: base, uncommitted: true, range: true}`.
   - `range` is false everywhere else, including the empty selection. Send sends the report as shown.
10. **Line targets:** a target's lines match the combined diff of its range. `old` numbers lines in the base, and `new` in the head or the working tree.

## Verification

Tests to add:
- **`SelectionSnapshotTests`:**
  - A report with `range` true reads and encodes it, for a commit range and for a working-tree range.
  - A report without `range` reads it as false.
  - `range` true is rejected, naming `range`: with a parent of `"empty"`, with a null parent, and without a commit or `uncommitted`.
  - `prefix(lines:)` keeps `range`.

Tests updated, because the report's encoding gains the field:
- `BudgetedSelectionTests.underItsLimitTheJSONIsTheWholeCompactEncoding` (`SelectionSnapshotTests.swift`): the expected JSON gains `"range":false` between `parent` and `repo`.
- `PrintSelectionTests.aValidFilePrintsCompactOnOneLineWithSortedKeysAndPlainSlashes` (`CLITests.swift`): the same.

Commands:
- `swift test --filter SelectionSnapshotTests`, then `swift test`.
- `node --test 'web/test/**/*.test.js'`.

Mock-mode review in Safari (`scripts/dev.sh`), on the recorded hashes: base "Rename util" `16c33b17543517e10cdb58d18be3b1380048dcf5`, tip "Empty commit" `35ed2a33fc79326a025f16bac3cb12d1437b2042`:
- **Commit range:** `?mock&navigate=<tip>&base=<base>`.
  - The toolbar reads `v0.1 → main` with 15, and the log holds the 15 commits, with a tail to the base.
  - Details and files show the combined changes, and the diff states are reachable: text, binary, LFS, mode, large, empty.
  - Choose a commit, toggle back, filter the log, and close: the log returns to all branches.
  - `heres.lastSelection` shows `range: true`, then false on a commit.
- **Lines:** `&file=src/app/main.txt&lines=19-21`, then `&lines=1-21` for the "only some" notice, and `&file=missing.txt` for "isn't changed in this range".
- **Working-tree range:** `?mock&navigate=uncommitted&base=<base>`.
  - The label reads `v0.1 → working tree`. `README.md` is absent, `big.txt` is listed, and untracked and conflicted files show.
  - The Uncommitted toggle shows the changes against HEAD and back.
- **Empty range:** `?mock&navigate=<tip>&base=<tip>` shows "No commits in this range" and "No changes in this range".
- **Download:** the commit range with `&notDownloaded` offers Download, which loads the changes. Then try it with `&actionError=download`.
- **No range:** `?mock` and `?mock&navigate=uncommitted` behave as before.

## Left to later steps

- `base` in real `heres://open` URLs and `takeNavigation` replies, and the CLI: step 4. Until then the app's targets carry no `base`, so the app behaves as before.

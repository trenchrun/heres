# Step 4: Selection report

## Goal

Each window keeps an app-wide state file up to date with what the user is looking at: the repo, the selected commit, the compared parent, the file, and the diff lines selected in the diff view.

## Files affected

- `web/js/diff-selection.js` (new): turns the selected diff-line positions into the report's lines.
- `web/test/diff-selection.test.js` (new): its tests.
- `web/js/diff-view.js`: maps the DOM text selection to line positions and reports them through `onSelectLines`.
- `web/js/main.js`: sends `setSelection`, debounced, when the commit, parent, file or selected lines change.
- `web/js/bridge.js`: the mock transport accepts `setSelection` and keeps the last report.
- `web/test/bridge.test.js`: mock `setSelection`.
- `Sources/GitCore/SelectionSnapshot.swift` (new): the state file's format and location, and the page's report.
- `Tests/GitCoreTests/SelectionSnapshotTests.swift` (new): its coding and validation.
- `Sources/GitCore/BridgeRequest.swift`: the `setSelection` kind.
- `Tests/GitCoreTests/BridgeRequestTests.swift`: `setSelection` decoding and its limits.
- `Sources/gitview/SelectionStore.swift` (new): the app-wide store that writes the file.
- `Sources/gitview/Bridge.swift`: hands reports to the store and replies with write failures.
- `Sources/gitview/RepoWindowController.swift`: tells the store about focus and close.
- `Sources/gitview/AppDelegate.swift`: owns the store, resets it at launch and deletes the file at quit.

## Change surface

### Page → Swift: `setSelection`

Params:

```
{ commit: string|null, parent: string|null, file: { path: string, oldPath: string|null }|null,
  lines: [{ kind: ' '|'-'|'+', old: number|null, new: number|null, text: string }], truncated: boolean }
```

- `parent` is the compared parent's hash, or `'empty'` for a root commit, as in the `changes` request.
- The reply is `{}`, or a `selectionFailed` error when the file can't be written.

### `diff-selection.js`

```js
/** Builds the report's lines from the positions of the selected diff lines: deduplicated, in file order, at most 400. */
export function selectedLines(file, positions) // positions: [{ hunk, index }] → { lines, truncated }
```

- Positions are indices into `file.hunks[hunk].lines[index]`.
- Duplicates go: a split layout shows a context line on both sides.
- `truncated` is true when more than 400 remain.
- `old`/`new` come from the line's `oldLine`/`newLine`.

### Diff view

- Option `onSelectLines(positions)`. It is called, debounced (~200 ms) on `selectionchange`, with the positions of the line rows the document selection touches inside the shown diff.
- A row counts when the selection range intersects its code. A partly selected line counts whole.
- It is called with `[]` when the selection collapses or leaves the diff, and when the diff changes.
- Hunk headers and filler rows have no position.

### `main.js`

- On each change of the selected commit, compared parent, shown file or selected lines, send one `setSelection` (debounced ~300 ms) with the current values.
- No commit → all null and `lines: []`.
- A failure shows in the notice: "Your selection couldn't be shared with agents: <message>". The next success clears it.

### Mock bridge

`setSelection` replies `{}` and keeps its params as `globalThis.gitview.lastSelection`, for review in the console.

### `SelectionSnapshot` (GitCore, read by the CLI in step 5)

```swift
/// The selection in every open window, most recently focused first, as the app writes it for the CLI.
public struct SelectionSnapshot: Sendable, Codable, Equatable {
    public static let version = 1
    public let version: Int
    public let windows: [WindowSelection]
    public static var fileURL: URL { get }   // ~/Library/Application Support/local.gitview/selection.json
}

/// One window's selection: its repo's top level, plus the page's report.
public struct WindowSelection: Sendable, Codable, Equatable { public let repo: String; public let report: SelectionReport }

/// What the page reports: commit, compared parent, file and selected lines, validated.
public struct SelectionReport: Sendable, Codable, Equatable { … }   // the fields of the setSelection params
```

- Decoding throws on a version other than 1.
- File shape: `{ "version": 1, "windows": [{ "repo", "commit", "parent", "file", "lines", "truncated" }] }`. The report's fields are flattened into the window object.
- **`setSelection` validation** (`invalidRequest`, naming the field):
  - `commit` and `parent` are `CommitHash`, `'empty'` (for `parent`) or null;
  - `file.path` and `file.oldPath` are `RepoPath`s;
  - at most 400 lines, each `kind` one of the three, line numbers positive integers or null;
  - params at most 256 KB once encoded.

### `SelectionStore` (app, `@MainActor`)

```swift
/// Keeps every window's selection and writes them to the state file, most recently focused first.
final class SelectionStore {
    init(fileURL: URL = SelectionSnapshot.fileURL)
    func update(_ report: SelectionReport, for key: RepoKey) throws   // writes; a write error goes back to the page
    func focus(_ key: RepoKey)
    func remove(_ key: RepoKey)
    func reset()                                                       // at launch: no windows, file rewritten empty
    func deleteFile()                                                  // at quit
}
```

- Writes are atomic, creating the folder when missing.
- `focus` and `remove` failures go to the console log. No window shows them: the next `update` reports a lasting write problem to the page.
- `windowDidBecomeKey` calls `focus`, and `windowWillClose` calls `remove`.

## Verification

- `node --test web/test/diff-selection.test.js web/test/bridge.test.js`, then the whole web suite.
  - Unified positions.
  - Split positions where a context line appears from both sides.
  - Out-of-order positions come back in file order.
  - 401 lines → 400 and `truncated`.
  - Added, removed and context line numbers.
  - The mock accepts `setSelection` and keeps the last report.
- `swift test`:
  - snapshot round trip with flattened report fields;
  - a version-2 file rejected;
  - each `setSelection` rejection and the 256 KB cap;
  - `SelectionStore` on a temporary file: order after `focus`, `remove`, `reset` and `deleteFile`, and an unwritable folder surfacing from `update`.
- Mock-mode review: select lines in unified and split layouts, and check the last report in the console (`gitview.lastSelection`) shows the right lines without duplicates.
- Launch check (ask first): with two repo windows, select lines in one, then focus the other. `~/Library/Application Support/local.gitview/selection.json` shows both, focused first, with the selected lines. Closing a window drops its entry, and quitting deletes the file.

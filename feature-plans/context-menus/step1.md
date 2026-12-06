# Step 1 — The diff's menu

## Goal

Right-clicking in the diff shows Heres' menu in place of WebKit's: send the lines or the file to an agent, comment on them, send the review, copy, copy a link to them, copy the path. Items show the shortcuts they mirror. The bridge learns to show those shortcuts, to add the standard Copy item, and to link files, lines and ranges.

## Files affected

| File | Change |
|---|---|
| `Sources/GitCore/BridgeRequest.swift` | `MenuShortcut`; `MenuItem` gains `shortcut` and the `copy` kind; `link` takes `base`, `file` and `lines` and rejects unknown keys |
| `Tests/GitCoreTests/BridgeRequestTests.swift` | Decoding and refusals of the new item fields and `link` fields |
| `Sources/Heres/MainMenu.swift` | Looks up a main-menu item's key equivalent by its action |
| `Sources/Heres/Bridge.swift` | `popUpMenu` sets shortcuts and builds the Copy item; `link` builds its `OpenTarget` from the new fields |
| `web/js/bridge.js` | The mock's `link` URL carries `base`, `file`, `lines` and `side` |
| `web/test/bridge.test.js` | The mock's `link` URL and its `{copy: true}` items |
| `web/js/diff-selection.js` | `lineRange`: the side and numbers that selected lines name |
| `web/test/diff-selection.test.js` | `lineRange`'s cases |
| `web/js/review.js` | `commentFromSelection` takes its lines from `lineRange` |
| `web/js/menus.js` | Shortcuts and the Copy item in items, `builder` and `joinMenus`; the new actions; `diffMenu` |
| `web/test/menus.test.js` | `diffMenu`; `joinMenus` keeping Copy items and shortcuts |
| `web/js/diff-view.js` | Catches right-clicks, applies the right-click rule, reports `onContextMenu` |
| `web/js/main.js` | Shows the diff's menu and runs the new actions |
| `docs/cli.md` | The right-click paragraph covers the diff's menu |

## Change surface

### Bridge: `contextMenu` items

Interface between page and app. An item is one of:

- `{id, title, enabled?, shortcut?}`. `shortcut` is `"sendSelection"`, `"addComment"` or `"sendReview"`; null counts as absent. Any other value is refused at `items[<i>].shortcut` with `expected sendSelection, addComment or sendReview`.
- `{copy: true}`, alone. A value other than `true`, or another key, is refused at that field, as `{separator: true}` is.
- `{separator: true}`, as today.

The 30-item limit counts all three kinds.

```swift
/// A main-menu command whose shortcut a context menu item shows.
public enum MenuShortcut: String, Sendable { case sendSelection, addComment, sendReview }

public enum MenuItem: Sendable, Equatable {
    case item(id: String, title: String, enabled: Bool, shortcut: MenuShortcut? = nil)
    case copy
    case separator
}
```

The reply is unchanged: `{chosen: <id> | null}`. Choosing Copy replies null.

### App: showing the items

- An item with a `shortcut` shows the key equivalent and modifiers of the main menu's item for that command. These are Edit ▸ Send Selection to Agent (⌘↩), Add Comment (⇧⌘K) and Send Review to Agent (⇧⌘↩). Choosing the item still replies its id: the page runs the action.
- `copy` is an enabled item titled Copy, with Edit ▸ Copy's key equivalent (⌘C). It sends `copy:` to the web view, so it copies what ⌘C copies: the selected code without the gutter.

```swift
/// The key equivalent and modifiers of the main menu's item whose action is `action`, or nil when it has none.
static func keyEquivalent(of action: Selector) -> (key: String, modifiers: NSEvent.ModifierFlags)?

let shortcut = MainMenu.keyEquivalent(of: #selector(RepoWindowController.sendSelection(_:)))
```

### Bridge: `link`

`link {commit, base?, file?, lines?: {side, start, end}}` → `{url}`:

- `commit` and `base` are full hashes.
- `file` is a repo path.
- `lines` is read as a note's lines are (`Params.lineRange`).
- Unknown keys are refused; `uncommitted` is one of them.
- The app builds `OpenTarget(folder: <the page's worktree root>, commit:, base:, file:, lines:)` and replies its `url`, so OpenTarget's refusals apply (`lines` requires a file).
- A request with only `commit` replies as today.

```swift
case link(commit: CommitHash, base: CommitHash?, file: RepoPath?, lines: LineRange?)
```

The mock replies `heres://open?repo=/fixtures/<set>&commit=…`. After `commit` come `base`, `file`, `lines` (`<start>` or `<start>-<end>`) and `side`, each only when given, in OpenTarget's order.

### `lineRange` (`diff-selection.js`)

```js
/** The side and first and last line numbers that selected diff lines name, as comments and links take them; null without a number on that side. */
export function lineRange(lines, column)

const range = lineRange(selectedLines(file, positions).lines, column);
```

The rule moves unchanged from `commentFromSelection`:

1. The side is the split layout's column when given. Otherwise it is `new` unless every line is a removed one.
2. Lines without a number on that side are skipped.
3. `start` is the first remaining number and `end` the last.

### Menus (`menus.js`)

- `MenuItem` gains the optional `shortcut` and the kind `{copy: true}`. `builder` adds both, and `joinMenus` carries them through. A Copy item has no id, so it never collides.
- New `MenuAction` kinds: `{kind: 'sendSelection'}`, `{kind: 'addComment'}`, `{kind: 'sendReview'}`.
- `link` gains the optional `base`, `file` and `lines`: `{kind: 'link', commit, base?, file?, lines?}`. The commit menu's action stays `{kind: 'link', commit}`.

```js
/** The diff pane's menu, acting on the window's selection: `lines` are the selected diff lines, `column` the split layout's column or null. */
export function diffMenu({ place, file, lines, column, hasText, drafts })

showMenu(diffMenu({ place: shownPlace(), file: state.diffShown.change, lines, column, hasText, drafts }), x, y);
```

`place` is the shown place as `notes.js` takes it, `file` the shown change, and `drafts` the review's draft count (`reviewCounts`, 0 without a review). The items, in order:

1. `send`: Send Lines to Agent with lines, else Send File to Agent; shortcut `sendSelection`; `{kind: 'sendSelection'}`.
2. `comment`: Comment on Lines with lines, else Comment on File; shortcut `addComment`; `{kind: 'addComment'}`.
3. `send-review`: Send Review to Agent, only while `drafts > 0`; shortcut `sendReview`; `{kind: 'sendReview'}`.
4. A separator.
5. Copy, only with `hasText`.
6. `copy-link`, only for a linkable place. The title is Copy Link to Lines with lines, else Copy Link to File. The action is `{kind: 'link', commit, base?, file: file.path, lines?}`, where `lines` is `lineRange(lines, column)` when there are lines.
7. `copy-path`: Copy Path; `{kind: 'copy', text: file.path}`.

A place is linkable when it is a commit shown against its first parent (`commit` is its hash), or a range whose head is a commit (`commit` is the head, `base` the range's base). The uncommitted changes and a range to the working tree aren't linkable. Step 2's menus use the same rule.

### Diff view (`diff-view.js`)

New option `onContextMenu({ x, y, hasText })`. `x` and `y` are the pointer's client coordinates. `hasText` tells whether the document's selection is non-collapsed and inside the pane.

| Right-click on | Behaviour |
|---|---|
| A button, a note or comment card, or the editor | Nothing: the event is left alone. Until step 2, WebKit's menu shows there |
| A diff line row among the selected rows | The selection stays. This includes a word WebKit selected in that row just before. Then the view reports |
| Another diff line row | Selects that whole row, in its column in the split layout, as `select` does for a target. The selection report is flushed, then the view reports |
| Anywhere else in the header or body | The selection stays; the view reports |

When it reports, the view prevents WebKit's menu.

### Page (`main.js`)

- `showDiffMenu` runs only while `state.diffShown` isn't null. Otherwise, with no file, a loading file or a failed load, there is no menu, and step 2 turns WebKit's off there.
- It flushes the selection, then builds `diffMenu` from:
  - the shown place;
  - the shown change;
  - the selected rows' lines (`selectedLines`) and column;
  - `hasText`;
  - the review's draft count.
- `runMenuAction` runs `sendSelection` with `sendToAgent()`, `addComment` with `addComment()` and `sendReview` with `sendReview()`. Their refusals and notices are the shortcuts' own.
- `link` passes `base`, `file` and `lines` to the `link` request when given.

## Verification

- `swift test --filter BridgeRequestTests`:
  - `contextMenu` decodes each of the three shortcuts, and absent or null as none;
  - it refuses an unknown shortcut at `items[<i>].shortcut`;
  - it decodes `{copy: true}` as `.copy`, and refuses `{copy: false}` and `{copy: true, id: …}` at the field;
  - `link` decodes `base`, `file` and `lines`;
  - it refuses `lines` without `file` at `lines`, a short `base` at `base`, a bad `lines.side` at `lines.side`, and an `uncommitted` key.
- `node --test web/test/diff-selection.test.js`, `lineRange`:
  - removed and added lines in the unified layout give the new side, skipping the removed numbers;
  - only removed lines give the old side;
  - the split layout's old column with a context and a removed line gives the old side;
  - lines across two hunks span from the first number to the last;
  - no lines give null.
- `node --test web/test/review.test.js`: the `commentFromSelection` tests pass unchanged.
- `node --test web/test/menus.test.js`, `diffMenu`:
  - lines in a commit against its first parent: the Lines titles with their shortcuts, Copy Link to Lines with the commit, path and `lineRange`'s lines, and Copy Path;
  - no lines: the File titles and a file link;
  - drafts: Send Review with its shortcut; no drafts: no Send Review;
  - `hasText`: a Copy item after the separator; no text: none;
  - the uncommitted changes, a range to the working tree, or a merge shown against its second parent: no Copy Link;
  - a range between commits: a link with `base`.
  - `joinMenus` keeps a Copy item and an item's shortcut.
- `node --test web/test/bridge.test.js`:
  - the mock's `link` with `base`, `file` and `lines` replies the URL with them in OpenTarget's order;
  - a menu holding `{copy: true}` is kept as `heres.lastMenu`, and `?menu=` never chooses the Copy item.
- `node --test 'web/test/**/*.test.js'` and `swift test` pass.
- Mock-mode review: run `scripts/dev.sh` and open `index.html?mock`, on `scripted.json`.
  - Select lines in a commit's diff and right-click them. `heres.lastMenu` holds the Lines items with their shortcuts, Copy, Copy Link to Lines and Copy Path.
  - Right-click a line outside the selection: that line is selected whole. On its gutter, the same.
  - With `?mock&menu=send`, `heres.lastSent` is the report with those lines.
  - With `menu=comment`, the editor opens on the lines.
  - With `menu=copy-link`, `heres.lastCopied` holds the link with `lines` and `side`.
  - With `?mock&navigate=uncommitted`, the diff's menu has no Copy Link.
- Launch: run `scripts/build.sh debug`, then `open build/Heres.app` on this repository, asked first.
  - The native menu shows ⌘↩, ⇧⌘K and ⌘C. With a saved draft, it also shows ⇧⌘↩.
  - Copy, then paste: the code without line numbers.
  - Right-click a word outside the selection: the word is selected and the actions take its line.
  - The commit row's menu is unchanged.
- `docs/cli.md`, the right-click paragraph:
  - the diff's menu, and what a right-click on a line selects;
  - text in the details pane keeps the standard menu, until step 2.

## Left to step 2

Changed-file rows, Send Commit, the details pane, narrowed Sends, and turning WebKit's menu off on buttons, cards and the rest of the window.

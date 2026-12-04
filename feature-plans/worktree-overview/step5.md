# Step 5 — Context menus

## Goal

Right-clicking a commit row, a ref or worktree label, a changes mark, or an overview row shows a native menu of actions on it, in place of WebKit's text menu. Worktrees get Switch, Review Work, Show Uncommitted Changes, Copy Path, Copy Branch Name, Reveal in Finder and their hints' commands. Commits get Copy Hash, Copy Subject and Copy Link, and refs get Copy Name.

## Files affected

| File | Change |
|---|---|
| `Sources/GitCore/BridgeRequest.swift` | `contextMenu`, `revealInFinder` and `link`, with their limits |
| `Sources/Heres/Bridge.swift` | Pops up an `NSMenu` and replies with the choice; reveals a listed worktree; builds a commit's link |
| `Sources/make-fixtures/main.swift` | The three kinds join the bridge-answered kinds the recorder refuses |
| `web/js/labels.js` | Labels carry what their menu needs: the ref's full name, the worktree's path, the count |
| `web/js/menus.js` (new) | Pure: each target's items, their combination, and the action each item stands for |
| `web/js/log-view.js` | `onContextMenu` with the row's commit, the label under the pointer and the point |
| `web/js/worktrees-view.js` | `onContextMenu` with the row's path and the point |
| `web/js/main.js` | Shows a menu through the bridge and runs the chosen action |
| `web/js/bridge.js` | Mock: `contextMenu` logs the items and picks `?menu=<id>`; `link` and `revealInFinder` succeed |
| `web/test/menus.test.js` (new) | Items and actions per target |
| `web/test/labels.test.js` | The labels' new fields |
| `Tests/GitCoreTests/BridgeRequestTests.swift` | Decoding and limits |
| `README.md` | Context menus |

## Change surface

### Bridge

```swift
public enum MenuItem: Sendable, Equatable {
    case item(id: String, title: String, enabled: Bool)
    case separator
}
case contextMenu(items: [MenuItem], x: Double, y: Double)
case revealInFinder(path: String)
case link(CommitHash)
```

| Request | Params | Reply |
|---|---|---|
| `contextMenu` | `items`: 1 to 30 of `{id, title, enabled?}` (`enabled` defaults to true) or `{separator: true}`, unknown keys rejected; ids 1 to 100 characters and distinct; titles 1 to 200 characters. `x`, `y`: finite and ≥ 0, in CSS pixels from the viewport's top left | `{chosen}`: the chosen item's id, or null when the menu was dismissed |
| `revealInFinder` | `path`: absolute, checked as `showWorktree`'s | `{}` once Finder shows the folder selected; `invalidRequest` naming `path` when it isn't a live worktree in `client.worktrees()` |
| `link` | `commit`: a full hash | `{url}`: `OpenTarget(folder: <page's top level>, commit:, file: nil).url`, as `heres link --commit` prints it |

- **`contextMenu`** pops up the menu at the point in the web view: CSS pixels times `pageZoom`, flipped when the view isn't flipped. It replies after the menu closes.
- **`revealInFinder`** calls `NSWorkspace.activateFileViewerSelecting`.
- **The recorder** refuses the three kinds, as it does `copyText` (`Sources/make-fixtures/main.swift:99`).

### `labels.js`

- `Label` gains `ref` (the full ref name, for `local`, `current`, `remote` and `tag` labels), `worktreePath` (for a branch label marked as checked out in another worktree, a detached worktree label, and a `changes` label), and `count` (for a `changes` label).
- Existing fields and texts don't change.

### `menus.js`

```js
/** @typedef {{ id: string, title: string, enabled?: boolean } | { separator: true }} MenuItem */
/** @typedef {{ kind: 'switch'|'work'|'uncommitted'|'reveal', path: string } | { kind: 'copy', text: string } | { kind: 'link', commit: string }} MenuAction */
/** @typedef {{ items: MenuItem[], actions: Map<string, MenuAction> }} Menu */

/** A worktree's menu; `hints` only from an overview row, `count` its uncommitted paths when known, `baseName` null without a base. */
export function worktreeMenu({ path, branch, prunable }, { root, baseName, count, hints }) // → Menu
export function commitMenu({ hash, subject }) // → Menu
export function refMenu({ ref, text }) // → Menu
/** Joins menus in order with a separator between them. */
export function joinMenus(...menus) // → Menu
```

**Worktree menu:**
1. Switch to Worktree (`switch`), disabled when `path` is `root`.
2. Review Work Since `<baseName>` (`work`). Without a base it reads "Review Work" and is disabled.
3. Show Uncommitted Changes (`uncommitted`), disabled when `count` is 0.
4. A separator.
5. Copy Path, then Copy Branch Name when `branch` is set (its short name), then Reveal in Finder.
6. For each hint: Copy Remove Command, Copy Unlock Command or Copy Prune Command, after a separator.
- A prunable worktree's menu holds only Copy Path and its hints.

**Commit menu:** Copy Hash (the full hash), Copy Subject, Copy Link (`link`).

**Ref menu:** Copy Name (the label's text, such as `origin/main`).

**Targets,** decided in `main.js`:
- **A label in a row:** a label with `worktreePath` gives the worktree menu, and any other label the ref menu. Either way, it's joined with the row's commit menu.
- **A row elsewhere:** the commit menu.
- **An overview row:** the worktree menu with the row's hints.
- **Labels' data:** a label's branch and prunable state come from the latest `worktrees` reply. Its count comes from step 4's changes, and the base name from the reply's `base`.

### Views

- **`log-view.js`:**
  - A `contextmenu` on a row calls `onContextMenu({ hash, label, x, y })`, with `label` the `Label` drawn under the pointer or null, and prevents WebKit's menu.
  - The selection and focus don't change.
- **`worktrees-view.js`:** a `contextmenu` on a row calls `onContextMenu({ path, x, y })`, and prevents WebKit's menu.
- **Unchanged:** right-clicks elsewhere, such as text in the details and diff panes or the comment editor, keep WebKit's menu.

### `main.js`

- It builds the menu, requests `contextMenu` with `event.clientX`, `event.clientY`, and runs the chosen action:
  - `copy`: `copyText`;
  - `link`: `link`, then `copyText` of its URL;
  - `switch`, `work`, `uncommitted`: `showWorktree {path, open?}`, failing with step 3's notices;
  - `reveal`: `revealInFinder`.
- A failed request shows its message in the toolbar notice.

## Verification

- **`menus.test.js`:**
  - **The worktree menu:**
    - for the shown worktree (Switch disabled);
    - for another one with and without a base;
    - with count 0;
    - detached (no Copy Branch Name);
    - prunable;
    - with each hint.
  - **Commit and ref menus.**
  - **`joinMenus`:** separators, distinct ids across joined menus, and each id's action.
- **`labels.test.js`:** `ref`, `worktreePath` and `count` on the scripted labels.
- **`BridgeRequestTests`:**
  - each kind decodes;
  - 0 and 31 items;
  - a duplicate id;
  - an empty or 201-character title;
  - an unknown item key;
  - a negative or missing coordinate;
  - a relative path;
  - a short hash for `link`.
- **Mock mode:** `scripts/dev.sh`, `index.html?mock` in Safari:
  - right-click a commit row, a branch label, a worktree label, a changes mark and an overview row, then check `globalThis.heres.lastMenu` against the expected items;
  - with `?menu=copy-path` (or the ids `menus.js` defines), check the action runs.
- **Launch** (asked first):
  - each menu appears at the pointer, at the default zoom and after the window moves between displays;
  - Reveal in Finder selects the worktree's folder;
  - Copy Link's URL opens the commit;
  - Review Work from a worktree label opens its range;
  - text in the diff pane still gets WebKit's menu.
- **Commands:** `node --test web/test/menus.test.js`, `node --test 'web/test/**/*.test.js'`, `swift test --filter BridgeRequestTests`, `scripts/build.sh`.

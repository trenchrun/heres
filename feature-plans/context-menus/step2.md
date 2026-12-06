# Step 2 — Menus everywhere else

## Goal

Right-clicking a changed-file row, a commit row or the details pane shows Heres' menu, with a Send that acts on exactly what was right-clicked. Everywhere else in the window, WebKit's menu is turned off, except in text fields.

## Files affected

| File | Change |
|---|---|
| `web/js/menus.js` | `narrowReport`; the `send` and `commentFile` actions; Send Commit in `commitMenu`; `fileMenu`; `detailsMenu` |
| `web/test/menus.test.js` | `narrowReport`, `fileMenu`, `detailsMenu`; the commit menu's tests take Send Commit |
| `web/js/files-view.js` | File rows report `onContextMenu` |
| `web/js/details-view.js` | Reports `onContextMenu` while it shows a commit or a summary |
| `web/js/main.js` | Shows the file and details menus, runs narrowed Sends and Comment on File, turns WebKit's menu off outside text fields |
| `docs/cli.md` | The right-click paragraph covers every menu |

## Change surface

### Narrowed reports (`menus.js`)

```js
/** @typedef {{ commit: { hash: string, parents: string[] } } | { place: true } | { file: { path: string, oldPath: string | null } }} SendScope */

/** The report a Send of what was right-clicked carries: the window's `report` narrowed to `scope`, with no note. */
export function narrowReport(report, scope)

const sent = narrowReport(state.report, { file: { path: change.path, oldPath: change.oldPath } });
```

1. `place`: the report with no file, no lines and `truncated` false.
2. `file`: the report with that file, no lines and `truncated` false.
3. `commit`, when the report shows that commit (its `commit` is the hash, and it's neither uncommitted nor a range): as `place`, so the shown parent is kept.
4. `commit`, otherwise: the commit against its first parent, or `'empty'` for a root commit. No file, no lines, `truncated`, `uncommitted` and `range` false.

### Menus (`menus.js`)

New `MenuAction` kinds: `{kind: 'send', scope}` and `{kind: 'commentFile', path}`.

- **`commitMenu`** starts with `send-commit` (Send Commit to Agent, `{kind: 'send', scope: {commit: {hash, parents}}}`) and a separator, before its copy items. Its input gains `parents`. `joinMenus` and the label menus are unchanged, so a label's items still come first.

```js
/** A changed file's menu, acting on that file in the shown place without selecting it. */
export function fileMenu({ path, oldPath }, { place, drafts })

showMenu(fileMenu(change, { place: shownPlace(), drafts }), x, y);
```

Items, in order:
1. `send-file`: Send File to Agent; `{kind: 'send', scope: {file: {path, oldPath}}}`.
2. `comment-file`: Comment on File; `{kind: 'commentFile', path}`.
3. `send-review`: Send Review to Agent, only while `drafts > 0`; shortcut `sendReview`; `{kind: 'sendReview'}`.
4. A separator.
5. `copy-path`: Copy Path.
6. `copy-link`: Copy Link to File, for a linkable place (step 1's rule).

No shortcut on items 1 and 2: they don't act on the window's selection.

```js
/** The details pane's menu: Copy with a text selection, then the commit's menu, or a Send of the uncommitted changes or the range. */
export function detailsMenu({ place, commit, hasText })

showMenu(detailsMenu({ place: shownPlace(), commit: state.selected, hasText }), x, y);
```

1. With `hasText`: Copy, then a separator.
2. Then, by what the pane shows:
   - a commit: `commitMenu(commit)`;
   - the uncommitted changes: `send-place`, Send Uncommitted Changes to Agent, `{kind: 'send', scope: {place: true}}`;
   - a range: `send-place`, Send Range to Agent. When the head is a commit, also `copy-link`, Copy Link, `{kind: 'link', commit: head, base}`.

### Views

- **Files view:** new option `onContextMenu({ change, x, y })`. A right-click on a file row reports its change and prevents WebKit's menu, without choosing the file. Folder rows, the header and the parent selector report nothing.
- **Details view:** new option `onContextMenu({ x, y, hasText })`, reported only while the pane shows a commit's details, the uncommitted summary or a range's summary. Buttons, cards and the editor report nothing. `hasText` is a non-collapsed selection inside the pane.

### Page (`main.js`)

- **The `send` action:**
  - builds `narrowReport(state.report, scope)`;
  - sets its note to `reportedNote(notes, current, shownPlace(), file)` when the window shows the sent place (the `place` and `file` scopes, and the shown commit), else null;
  - sends it with `sendSelection`, showing the sent or failed notice as `sendToAgent` does;
  - then shares the window's own report again at once, through the debounced share's path. The stored selection is then what the window shows, while its Send keeps what was sent.
- **The `commentFile` action:** with the same refusals as `addComment`, it selects the file in the files pane, as a click does, and opens the editor on it as a file comment (`commentFromSelection` with that change and no rows).
- **The log menu:** passes the commit's parents to `commitMenu`.
- **WebKit's menu:** a document-level `contextmenu` listener prevents it unless a view already handled the event, or the target is inside a `textarea` or a text-entry `input` (the search field). The comment editor and the search field keep WebKit's menu.

| Right-click on | Menu |
|---|---|
| A file row | `fileMenu` |
| A commit row, or its label | The label's items if any, then `commitMenu` with Send Commit |
| The details pane, showing something | `detailsMenu` |
| The diff | Step 1's `diffMenu` |
| The search field, the comment editor | WebKit's |
| Anything else: folder rows, toolbar, footer, cards, buttons, empty areas, panes while loading | None |

## Verification

- `node --test web/test/menus.test.js`:
  - `narrowReport`:
    - `place` drops the file and lines;
    - `file` swaps in the file and drops the lines;
    - the shown commit keeps its shown parent;
    - another commit is against its first parent, and a root commit against `'empty'`;
    - a commit while the uncommitted changes or a range show is against its first parent, with `range` and `uncommitted` false.
  - `commitMenu`'s existing tests take Send Commit to Agent and the separator first, with the copy items unchanged.
  - `fileMenu`:
    - a commit place lists Send File, Comment on File, Copy Path and Copy Link to File;
    - drafts add Send Review with its shortcut;
    - the uncommitted changes have no Copy Link;
    - a range between commits links with `base`;
    - Comment on File's action carries the path.
  - `detailsMenu`:
    - a commit gives `commitMenu`, behind Copy with `hasText`;
    - the uncommitted changes give Send Uncommitted Changes;
    - a range between commits gives Send Range and Copy Link;
    - a range to the working tree gives no Copy Link.
- `node --test 'web/test/**/*.test.js'` passes.
- Mock-mode review: run `scripts/dev.sh`, on `scripted.json`. Open `index.html?mock`, then `?mock&navigate=uncommitted` (`scripted-edited.json`), then `?mock&navigate=<head>&base=<base>` for a range.
  - Right-click a file row that isn't shown: `heres.lastMenu` holds `fileMenu`, and the shown file doesn't change.
  - With `?mock&menu=send-file`, `heres.lastSent` is that file with no lines, and `heres.lastSelection` then returns to the window's report.
  - `menu=comment-file` selects the file and opens the editor on it.
  - `menu=send-commit` on a commit row that isn't selected sends that commit against its first parent, without a file.
  - The details pane's menu, for a commit, the uncommitted changes and a range.
  - Right-clicking a folder row, the toolbar or an empty area shows no browser menu. The search field and the comment editor keep the browser's.
- Launch, asked first: run `scripts/build.sh debug`, then `open build/Heres.app` on this repository.
  - Each surface's native menu.
  - Cut, Copy and Paste in the search field and the comment editor.
  - No menu on buttons, cards and empty areas.
  - `heres selection` after a narrowed Send prints what the window shows.
- `docs/cli.md`, the right-click paragraph:
  - every menu;
  - Send acting on what was right-clicked, against a commit's first parent unless the window shows it;
  - the shortcuts the items show;
  - text fields keeping the standard menu.

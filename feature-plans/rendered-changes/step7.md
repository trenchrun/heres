# Step 7: the one scroll's selections, comments and targets

## Goal

The one scroll's sections work as the diff pane does. Lines selected in a section's line diff are what Send Selection, `heres selection` and comments act on. A section's Comment, Add Comment and the context menus act on that section. The comment editor opens in its file's section. `--lines` targets select rows or highlight blocks in their section, and stepping through notes and comments brings each one's section into view. Product mode's Changes become What changed.

## Files affected

| File | Change |
|---|---|
| `web/js/changes-scroll.js` | `reportedKey`: the section the window reports |
| `web/test/changes-scroll.test.js` | `reportedKey` |
| `web/js/changes-scroll-view.js` | Forwards each section's activity, selection, Comment and right-clicks; selects, highlights and reveals in a section |
| `web/js/diff-view.js` | `onActivate`, reported by an embedded view when it's clicked or its lines are selected |
| `web/js/main.js` | The report, Comment, Add Comment, the editor, Send Selection, the context menus, line targets, and notes and comments stepping, through the reported section |
| `Sources/GitCore/Modes.swift` | Product chooses `whatChanged` |
| `Tests/GitCoreTests/ModesTests.swift` | Product's choices |
| `web/test/fixtures/modes.json` | Re-recorded |
| `docs/settings.md` | What changed, Product's Changes |
| `README.md` | Product mode's What changed and the file views |

## Change surface

### The reported section (`changes-scroll.js`)

```js
/** The key of the section the window reports after an event, or null: clicks, selections, Comment, editors, targets and reveals move it; a new place clears it. */
export function reportedKey(current, event, keys);
```

| Event | Reported section |
|---|---|
| A click in a section, a line selection in it, or its Comment | that section |
| A target with `file`, a note's or a comment's reveal, or the editor opening on a file | that file's section |
| Another version, the uncommitted changes, or another range shown | none |
| The reported file leaving the changes | none |
| Scrolling | unchanged |

### The window's report and actions (`main.js`)

- **The selection report:**
  - its `file` is the reported section's change, or null;
  - its `lines` are the rows selected in that section's line diff, or none for a section shown by its view.
  - The report's shape doesn't change.
- **Comment and Add Comment:**
  - A section's Comment, and Edit ▸ Add Comment, open the editor on the reported section's selected rows, else on its file, through `commentFromSelection` with that section's change, patch and rows.
  - With no reported section, Add Comment shows the notice the diff pane shows with no file selected.
- **The editor** shows in the section of its `place.file`. Saving, cancelling, editing and deleting work as in the diff pane, and the cards move between sections only through their files.
- **Send Selection** (⌘↩, with Send Selection on) sends the report, as today.
- **Context menus:**
  - A right-click in a section's body opens `diffMenu` with that section's change, selected rows and column.
  - A right-click on its header opens `fileMenu` for its change.
  - Either makes the section the reported one first.
- **Line targets** load the target's section if needed, then select its rows in a line diff or highlight its blocks in a rendered view, as the diff pane does.
- **Previous and Next Note, Previous and Next Comment** reveal each card in its file's section, loading it first. A note or comment that's on no listed file shows where it shows today.

### The scroll view's controls

```js
/** Selects a target's rows, or highlights its blocks, in the section of `file`, loading it first. */
selectLines(file, lineTarget);
/** Scrolls note `number`'s card, or comment `key`'s, into view in its section, loading it first; resolves false when no section shows it. */
revealNote(number, file);
revealComment(key, file);
/** The reported section's selected rows and column, as the diff view's `selectedRows`. */
selectedRows();
```

Callback added to `createChangesScroll`: `onActivate(key)`, `onSelectLines(key, positions)`, `onAddComment(key)` and `onContextMenu(key, { x, y, hasText, header })`.

### Product's defaults

`productChoices` adds `changes: whatChanged`.

## Verification

- `node --test web/test/changes-scroll.test.js`: `reportedKey` for each event in the table, and a reported key cleared when its file leaves.
- `node --test web/test/tools.test.js web/test/review.test.js`: unchanged and passing.
- `swift test --filter ToolCatalogTests`: Product chooses What changed. Engineering still chooses Files and line diff.
- `swift run make-fixtures` changes only `modes.json`.
- **Mock-mode review** of `?mock=book&mode=product`:
  - What changed by default;
  - in Speed up the build script, rows selected in `build.js`'s section, Comment, typing, saving, editing and deleting a draft;
  - Comment in a rendered chapter's header making a file comment;
  - the review bar's counts and Send Review (⇧⌘↩) with `globalThis.heres.lastReviewSent`;
  - right-click menus in a body and on a header.
- **Mock-mode review** of `?mock=book&mode=product&on=selection`: ⌘↩ after selecting rows sends the section's file and lines, read from `globalThis.heres.lastSent`. A click in a rendered section sends its file without lines.
- **Mock-mode review** of `?mock=book&mode=product&notes`: Next Note through every note, each in its section, with the appendix fold opening.
- **Mock-mode review** of `?mock=book&mode=product&navigate=<Speed up the build script's hash>&file=build.js&lines=2-3`: the rows selected in `build.js`'s section. With `file=chapters/02-harbour.md` and a line on Rename chapter two, the block highlighted.
- **Mock-mode review** of `?mock&on=whatChanged&agent` (scripted, Engineering): comments sent with Send Review and the mock agent's replies shown in their sections.

## Tests changed

| Test | Change | Reason |
|---|---|---|
| `ModesTests.swift` `productChoosesPlainWordsTheTimelineAndTheTimelineCard` | Becomes `productChoosesPlainWordsTheTimelineTheTimelineCardAndWhatChanged` | Product's new Changes default |

## Left to later steps

The summary at the top of the scroll and in the selected card: step 8.

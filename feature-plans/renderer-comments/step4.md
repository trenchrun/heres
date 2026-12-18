# Step 4 — Comments on tables

## Goal

In the Table and Spreadsheet views, the user selects cells as in a spreadsheet and comments on them. They can also comment on a whole sheet, or click Undo this or Keep this on a changed cell or an added or removed row. Commented cells are highlighted, and cards sit under their last row, in a workbook too. Each comment takes a screenshot while Screenshots is on.

This step also builds what every file view shares with the page:

- the shown view's mark, which Comment and ⇧⌘K use;
- a unit's Comment;
- changes' actions by view kind.

Steps 6 and 7 add their views to it.

## Files affected

| File | Change |
|---|---|
| `web/js/table-view.js` | The cell selection, range highlights, cards under rows and headings, a sheet's Comment, Undo/Keep on cells and rows |
| `web/js/diff-view.js` | Places a table's comments with `placeTableComments`; `selectedMark()` and `clearMark()`; passes a unit's Comment and change actions on |
| `web/js/changes-scroll-view.js` | The same by section |
| `web/js/main.js` | Comments from a mark by view kind; a unit's Comment; drafts by view kind; screenshots of them |
| `web/js/words.js` | The controls' texts, in both vocabularies |
| `web/js/modes-model.js` | Screenshots' description names file views |
| `web/css/app.css` | The cell selection, highlights, cards in the grid, the heading's and changes' controls |
| `docs/settings.md` | Screenshots in file views |

## Change surface

### The shown view's mark (`diff-view.js`, `changes-scroll-view.js`)

`selectedRuns()` becomes `selectedMark()`, and the one scroll's `selectedRuns(key)` becomes `selectedMark(key)`, beside a new `clearMark(key)`:

```js
/** The shown file view's mark: selected text by item, or selected cells, with its rectangle in the page's viewport; null when it holds none. */
selectedMark() // → { kind: 'runs', runs: SelectedRun[], rect } | { kind: 'cells', cells: CellRect, rect } | null
/** Clears the shown file view's cell selection, once a comment is made from it. */
clearMark()
```

- Prose and Word views give their runs, as `selectedRuns` did.
- Table views give their cells.
- Other views give null until steps 6 and 7.

New callbacks, beside `onChangeAction` and `onPickComment`:

| Callback | Called with |
|---|---|
| `onCommentUnit(unit, shown)` | A unit's Comment: `{ sheet, rect }` for a sheet's heading; steps 6 and 7 add `{ at, rect }` for their units |
| `onChangeAction(action, shown)` | As now for prose; in a table view, `{ sheet, at, change, action, rect }` |

In the one scroll each reaches the page with the section's key first, as `onChangeAction` does now.

### The table view (`table-view.js`)

`show` gains inputs:

| Input | Meaning |
|---|---|
| `comments.under` | `Map(sheet → Map(at → nodes))`: comment cards and the editor under a grid item, after its notes |
| `comments.headings` | `Map(sheet → nodes)`: cards and the editor under a sheet's heading |
| `comments.highlights` | `[{ key, sheet, items, columns }]` from `placeTableComments`; `key` is null for the editor |
| `current` | The current comment's key |
| `changes` | Whether changes offer Undo this and Keep this |
| `selectable` | Whether cells can be selected: while comments can be added |

New callbacks: `onCommentSheet({ sheet, rect })` and `onChangeAction({ sheet, at, change, action, rect })`. It returns:

```js
/** The selected cells, or the cells a text selection in a grid starts and ends in, with their rectangle in the page's viewport; null for none. */
selectedCells() // → { cells: CellRect, rect } | null
/** Clears the cell selection. */
clearSelection()
```

**States:**

- **Cell selection,** while `selectable`:
  - A click on a cell selects it. Shift-click extends the rectangle from the first cell to the clicked one.
  - A click on a row number selects the row across every column, and on a column letter the column across every row of the sheet, folded ones included. Shift-click extends them.
  - The selection is drawn as a spreadsheet's: a fill and an outline around the rectangle. It stays within one grid; a click in another sheet's grid starts a new one.
  - Dragging selects text as now. On a text selection, the cell selection clears. `selectedCells()` then gives the rectangle from the cell holding the selection's start to the one holding its end, when both are in the same grid.
  - Esc, outside an editor or a field, clears it. So do a click in the view outside the grid's cells, numbers and letters, and drawing another file. Redrawing the same file keeps it.
- **Highlights.**
  - Each entry's cells have a light fill, and the current comment's a stronger one with an outline. The editor's cells show as current.
  - A click on a highlighted cell selects it, as any cell.
- **Cards.**
  - Under-item nodes go in a full-width row under their item, after its notes, as cards do today.
  - Heading nodes go under the sheet's heading, before its grid.
  - In a workbook, an item holding a card, the editor or a highlight stays out of folds. An unchanged sheet holding any of them shows open.
- **A sheet's Comment.** In a workbook, pointing at a sheet's heading shows Comment at its end. It calls `onCommentSheet`, with the rectangle of the heading and the grid's visible part. It takes no focus.
- **Changes,** with `changes` on and the change in `tableChangesOf`:
  - pointing at a changed cell shows Undo this and Keep this at its corner;
  - pointing at an added or removed row's number shows them for the row.

  They take no focus, and give the cell's or the row's rectangle.

### The diff view

- **Tables** place comments with `placeTableComments(view, file, comments, rows)`:
  - `top` joins the top cards;
  - `under`, `headings` and `highlights` go to the table view;
  - notes keep today's placement.
- **`changes`** is on while comments can be added, no editor holds text, and the file's status is `changed`.
- **`selectable`** follows `commenting`.
- **`revealComment(key)`** scrolls to a table comment's first highlighted cell, then its card.

### The page (`main.js`)

- **`addComment`**, after the Website view:
  1. It takes the acted view's `selectedMark()`.
  2. Runs in a prose or Word view go through `selectionFields`, as now.
  3. Cells in a table view go through `cellFields`.
  4. Without a mark, it comments on the selected lines or the file, as now.
  5. A refusal shows as a notice. Otherwise it takes the screenshot of the mark's rectangle, opens the editor with the fields, and clears the mark.
- **A unit's Comment** (`onCommentUnit`):
  1. `addRefusal` comes first.
  2. The fields come from the view's kind: `sheetFields` for a sheet.
  3. With the place's fields from `commentFromSelection` and the screenshot of the unit's rectangle, the editor opens.
- **Undo this and Keep this** (`onChangeAction`) take their draft from the view's kind: `changeDraft` for prose and Word, `tableChangeDraft` for tables. The draft is added at once with its screenshot, as now.
- **Uncommitted comments** keep `head`, as now.

### Settings' Screenshots

The tool's description becomes "A picture of what you saw with each comment on rendered text, a page or a file view, which the agent reads." `docs/settings.md`'s Screenshots line names file views.

## Verification

- `node --test`: existing suites, with `modes-model.test.js` where it reads the description.
- **Mock-mode review of `?mock=data&mode=product`,** window at least 1,100 px wide:
  - "Fix two claim amounts", `data/claims.csv`:
    - a click on a changed amount, then Shift-click two rows down, shows the selection;
    - Comment opens the editor under the last row, the cells highlighted as current, and the selection cleared;
    - saved, the card is labelled with the range, and `globalThis.heres.screenshots.taken` holds its screenshot;
    - after Send Review, `globalThis.heres.lastReviewSent` shows `range`, `values`, `side`, `lines` and `diffLines`;
    - a click on a row number and on a column letter selects them;
    - a text selection across two cells comments on their rectangle;
    - Undo this on a changed cell adds a draft at once.
  - "Update the budget", `reports/budget.xlsx`:
    - a range on the changed sheet: its card under its last row, outside folds, with `sheet` sent;
    - a sheet's Comment: the card under its heading;
    - Undo this on a removed row: the draft on `old`, with the old row number;
    - a range on an unchanged sheet opened by its name keeps it open after the comment;
    - Esc and a click outside the grid clear the selection.
  - "Add a region column": cells of the added column on `new`.
- **Mock-mode review of `?mock=data&on=tableView,spreadsheetView`** in Engineering mode: the same in git words; with Reviews turned off, cells don't select and no controls show.
- **Mock-mode review of `?mock=book&mode=product`** and of `?mock=office&mode=product`: prose and Word comments unchanged through `selectedMark`.
- **Mock-mode review of `settings.html?mock`:** Screenshots' new description.

## Left for later

- Settings, notebook cells, slides and PDF pages: steps 5 to 7, which add their marks, units and drafts to the same paths.

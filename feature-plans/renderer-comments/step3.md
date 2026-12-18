# Step 3 — The table comments model

## Goal

The pure decisions behind comments on the Table and Spreadsheet views, tested under node:

- what a rectangle of cells becomes: its sheet, range, values, side and lines;
- what a whole sheet's comment holds;
- the changes a table offers for Undo this and Keep this, and their drafts;
- where each comment of a table view is now: at the top, under a row, under a sheet's heading, and which cells it highlights.

`review.js` gains the lines and diff lines of hunk rows, shared with prose. Step 4 draws all this.

## Files affected

| File | Change |
|---|---|
| `web/js/table-comments.js` | New: a rectangle's fields, a sheet's fields, table changes and their drafts, placement |
| `web/js/review.js` | `lineFields`: the lines and diff lines of hunk rows on a side |
| `web/js/prose-comments.js` | Its private lines helper uses `lineFields` |
| `web/js/words.js` | `review.selectCells`, in both vocabularies |
| `web/test/table-comments.test.js` | New: each rule on small tables and on the `data` set |
| `web/test/review.test.js` | `lineFields` |

## Change surface

### Lines of hunk rows (`review.js`)

```js
/** The lines and diffLines of a whole-file patch's hunk rows on a side; null for none or more than 400 lines. */
export function lineFields(file, rows, side) // → { lines, diffLines } | null

const lines = lineFields(file, items.flatMap((item) => item.rows), 'new');
```

Prose keeps refusing a selection over 400 lines with `TOO_MANY_LINES`. The new modules leave the fields out instead.

### Rectangles

```js
/** @typedef {{ sheet: number, rows: [number, number], columns: [number, number] }} CellRect
               a table view's sheet index, then grid item indices (`gridItems` order) and merged column indices, each first and last inclusive */

/** A rectangle's comment fields: sheet, range, values, side, and lines and diffLines in a CSV or TSV file; or the notice refusing it. */
export function cellFields(view, file, rect, words) // → { fields } | { refused }

const result = cellFields(shown.view, shown.file, { sheet: 0, rows: [3, 5], columns: [1, 2] }, state.words);
```

`view` is the diff view's table view: `{ kind: 'table', status, sheets }`. A CSV or TSV file has one sheet named null.

This is a decision, as the summary's "A cell rectangle's fields" states:

1. **Sides of a cell.**
   - A cell is on `old` unless its row or its column was added.
   - It's on `new` unless its row or its column was removed.
   - A cell in a removed row and an added column is on neither, and doesn't count.
2. **The side** is `new` when any cell of the rectangle is on `new`, else `old`. A rectangle with no cell on either side refuses with `words.review.selectCells`: "Select cells to comment on them."
3. **The range** spans the rectangle's cells on the side:
   - rows from the smallest to the largest of their row numbers on the side: a row's `number`, or `oldNumber` on `old` for a paired row;
   - columns from the first to the last of their column numbers on the side: a merged column's `new` or `old` index plus 1;
   - written as `CellRange` writes it, such as `B4` or `B4:C6`.
4. **The values** are the range's cells on the side, row by row:
   - each as `shownText` gives it: its `text` on `new`; on `old`, a changed cell's `old`, else its `text`;
   - a row or a cell the sheet doesn't hold on that side is `''`;
   - left out over 50 cells, or over 1,000 UTF-16 code units together.
5. **The sheet** is the sheet's name on the side: `oldName ?? name` on `old`, `name` on `new`. A CSV or TSV file has no `sheet`.
6. **The lines**, in a CSV or TSV file, are `lineFields` of the hunk rows of the rectangle's rows on the side. Absent when it gives null.

A removed row's `number` and a removed column's letter are already its old ones, as the grid shows them.

### A whole sheet

```js
/** A sheet's comment fields: its name on its side, `old` for a removed sheet, else `new`. */
export function sheetFields(view, sheet) // → { fields: { sheet, side } }
```

### Changes

```js
/** The changes a grid row of a sheet offers: each changed cell by its merged column, or the whole row when it was added or removed. */
export function tableChangesOf(view, sheet, at) // → [{ column: number }] | [{ row: true }] | []
/** A table change's draft: its fields and text, for 'undo' or 'keep'; or the notice refusing it. */
export function tableChangeDraft(view, file, { sheet, at, change }, action, words) // → { fields, text } | { refused }
```

- **Where changes are.** In a CSV or TSV file whose status is `changed`, or in a workbook's sheet whose status is `changed`. Added, removed, renamed-only and unchanged sheets, and added or deleted files, offer none.
- **What a change is:**
  - in a changed row, its header included, each cell whose status is `changed`;
  - an added or removed row, as one change.
- **Its fields** are `cellFields` of the change's rectangle: the cell, or the row across every merged column. A changed cell is on `new`, an added row on `new`, and a removed row on `old`.
- **Its text** is `words.review.undoChange` or `words.review.keepChange`.

### Placement

```js
/** A table view's comments, the editor's among them: at the top, under a grid item or a sheet's heading, and the cells each highlights. */
export function placeTableComments(view, file, comments, rows)
// → { top: [{ comment, located }], under: Map(sheet → Map(at → [{ comment, located }])),
//     headings: Map(sheet → [{ comment, located }]), highlights: [{ key, sheet, items: number[], columns: number[] }] }
```

This is a decision, as the summary's "Finding a comment on its own place" states:

1. **File comments,** and comments outdated by their lines, go to the top, as `placeComments` puts them.
2. **Line comments** without a range, in a CSV or TSV file, go under the item holding their located last row, as today.
3. **A comment with a range and `diffLines`** is located by `locateComment`. When in place or moved:
   - it goes under the item holding its located last row;
   - it highlights the items holding its located rows, in the merged columns whose number on its side is in its range.
4. **A comment with a range and no `diffLines`:**
   1. its sheet is the one whose name on its side is `sheet`, or a CSV or TSV file's only sheet;
   2. its items are the sheet's items on its side whose row number is in the range, and its columns the merged columns on its side within the range;
   3. it's found when it has at least one of each and, with `values`, the range's cells on its side, by rectangle rule 4, equal them;
   4. found, it goes under the last of its items, and highlights its items in its columns.
5. **A comment with `sheet` and no range** goes under that sheet's heading when the sheet is there.
6. **Not found** goes to the top as `changedSince`.
7. **Order** in each place keeps the order of `comments`, which the caller gives in step order.

## Verification

`node --test`:

- `table-comments.test.js`, on tables built with `tableDiff` from small rows:
  - a rectangle of paired cells on `new`; of removed rows only on `old`, with their old numbers; across removed and added rows on `new`, skipping the removed ones; a cell on neither side refused;
  - removed and added columns: letters on each side, a reordered column's old range spanning the old columns between;
  - values as `shownText` cuts them, old texts on `old`, empty cells for rows a sheet lacks; left out at 51 cells and at 1,001 code units;
  - lines from a CSV patch, and none over 400 lines;
  - a sheet's fields for added, removed and renamed sheets;
  - changes: changed cells by column, added and removed rows, none in an added file or an unchanged, renamed-only or added sheet; each draft's fields and text;
  - placement: each rule above, a moved CSV comment's highlight following its lines, a workbook range whose values changed going to the top.
- `table-comments.test.js`, on the `data` set:
  - "Fix two claim amounts" in `data/claims.csv`: a changed amount's rectangle gives its range, its value and its record's lines, and its draft;
  - "Add a region column": an added column's cells on `new`;
  - "Update the budget" in `reports/budget.xlsx`: a range on a changed sheet, a renamed sheet's old name on `old`, and placement on that diff.
- `review.test.js`: `lineFields` on each side, null for no rows and over 400 lines.
- `prose-comments.test.js` unchanged.

## Left for later

- The grid's selection, highlights, cards, Comment on a sheet and Undo/Keep controls: step 4.

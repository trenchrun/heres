# Step 5: Table view and Spreadsheet view

## Goal

CSV and TSV files, and Excel workbooks, show as grids in the diff pane and in the one scroll's sections, with the header's chooser offering Table. Notes, comments and `--lines` targets on a CSV's lines sit under or highlight its rows. Product mode turns both views on by default.

## Files affected

| File | Change |
|---|---|
| `web/js/table-view.js` | New: draws a table view's sheets, grids, folds, counts and cards |
| `web/js/diff-view.js` | Hosts the table body; places notes and comments under items; targets highlight rows |
| `web/js/main.js` | Loads a table's whole-file patch or a workbook's sides into the table view; the one scroll's estimate kind |
| `web/js/table-diff.js` | `countsText` and `shownText` for the view |
| `web/test/table-diff.test.js` | Both |
| `web/js/file-kinds.js` | `table` → `tableView`, `spreadsheet` → `spreadsheetView`; their choosers; binary tables offer nothing |
| `web/test/file-kinds.test.js` | Both kinds' switches, choosers and `offersView` |
| `web/js/words.js` | Chooser labels and titles, table texts and reasons, in both vocabularies |
| `web/js/changes-scroll.js` | `estimatedHeight` for `table`, `settings` and `notebook` |
| `web/test/changes-scroll.test.js` | The three estimates |
| `web/css/app.css` | The grid, sticky letters, numbers and header, marks, folds, sheet headings |
| `Sources/GitCore/Modes.swift` | Product's defaults gain `tableView` and `spreadsheetView` |
| `Tests/GitCoreTests/ModesTests.swift` | Product's defaults |
| `web/test/fixtures/modes.json`, `settings.json` | Regenerated |
| `docs/settings.md` | Table view and Spreadsheet view, on in Product mode |

## Change surface

### `file-kinds.js`

| Kind | Switch | Chooser: off / on | Title |
|---|---|---|---|
| `table` | `tableView` | `lines` / `table` | `tableTitle`: "CSV and TSV files show this way in {mode} mode." |
| `spreadsheet` | `spreadsheetView` | `info` / `table` | `spreadsheetTitle`: "Excel workbooks show this way in {mode} mode." |

`offersView` is false for a `table`, `settings` or `notebook` file git reads as binary, as for Markdown and text. A `spreadsheet` needs `binary`, as an image does.

### `table-diff.js`

```js
/** The counts line in the window's words, such as "12 cells changed, 3 rows added"; '' when nothing changed. */
export function countsText(counts, words);
/** A cell's text as the grid shows it: whitespace runs as one space, cut at 200 characters with "…"; `full` when it was cut. */
export function shownText(text);
```

### The loaded view

`viewedDiff` in `main.js` gains the two kinds. The view object, as diff-view receives it:

```js
/** @typedef {{ kind: 'table', status: 'added'|'removed'|'changed', sheets: SheetDiff[] }} TableView   a CSV is one sheet whose name is null */
```

- **`table`:**
  - It loads the whole-file patch, as documents do, when the result is `text` or `large`.
  - When the raw patch is at most 4 MiB (`MAX_TABLE_SIZE`), `csvDiff` makes the view.
  - Over the limit, the file shows the line diff with `tooLong`. A `CsvError` shows it with `unreadable`, naming the reason and line.
- **`spreadsheet`:**
  - With the result `binary`, it requests `content` for each side, as `comparedDiff` does.
  - `contentOf` gives the bytes, `readWorkbook` reads each side, and `workbookDiff` merges them.
  - A side's `tooLarge` or `notRegular` shows the file's sizes with that reason, as images do. A `WorkbookError` shows them with `unreadableWorkbook` and its reason.
  - The working side's `working` output joins the section's reload key, as images' does.
- **The one scroll.** `sectionView` returns `table` for both kinds while their switch is on.
- **Estimates.** `estimatedHeight` gains the three data views, so steps 7 and 9 only name theirs in `sectionView`:
  - `table`: a grid row per changed line, plus the counts line;
  - `settings`: an entry per changed line;
  - `notebook`: a prose line per changed line.

  Each is capped at a screen, as the others are.

### `table-view.js`

```js
/** Creates the table view in `root`; `onToggleFold(rows)` reports a fold opened or closed by the hunk rows it holds. */
export function createTableView(root, { onToggleFold = () => {} } = {});

view.show({ table, words, top, cards, highlight, openRows });
view.dispose();
```

- `top` is the nodes for the top: fallback lines, file-level cards, unplaced comments.
- `cards` maps an item index to the card nodes under it.
- `highlight` is a set of item indices, for a target.
- `openRows` is the hunk rows whose folds stay open, as the prose view takes them.

**States:**

| State | Shows |
|---|---|
| CSV, changed | The counts line, then the grid |
| CSV, added or removed | The grid of its one side, unmarked |
| Workbook | The counts line for the whole file, then each shown sheet with a heading: its name, its status ("Added", "Removed", "Renamed from Notes"), and its counts. Then one line listing the unchanged sheets by name, which opens each as a grid on click, and one line naming the sheets not shown |
| A sheet or table without rows | "No cells" in its place |
| Changed, without a change in the grid | "No cell changed" (a CSV whose only change is formatting, such as quotes or line endings) |

**The grid:**

- **Sticky edges.** A first row of column letters and a first column of row numbers, both sticky. When `header` is set, its row is sticky under the letters.
- **Rows.**
  - An unchanged row shows its cells.
  - A changed row marks its changed cells: the old text struck through, then the new.
  - A removed row is struck through whole; an added row is marked whole.
  - A removed row's number is its old number.
- **Columns.** A removed column's cells and letter are struck through; an added column's are marked. A changed header cell shows like a changed cell.
- **Formulas.** A cell whose formula changed but whose text didn't carries "Formula changed", with both formulas on hover.
- **Cut text.** A cut cell shows its full text on hover.
- **Folds.** A fold is a full-width row, "120 unchanged rows", which opens in place on click.
- **Cards.** Cards under an item are a full-width row under it.
- **Highlights.** A highlighted row is outlined, and the first one scrolls into view when a target arrives.
- **Width.** The grid scrolls sideways inside the view, so the header and sections keep the pane's width. Embedded in the one scroll, the view's height fits its content.

### `diff-view.js`

- **The body.** A `table` view draws through `createTableView`, beside the prose and image bodies.
- **Placement under items.** The rule that puts notes under the prose item holding their row becomes one helper for every view whose items carry `rows`:
  - notes and line comments key by `hunk:index`, as `placeNotes` and `placeComments` give them;
  - each key goes to the item `itemOfRow` names, over the folded items' flat list;
  - notes come before comments under the same item.

  Comments in a table view are placed by `placeComments` as in the line diff. The prose-only paths stay prose-only: quotes, the margin, older versions, Undo this and Keep this.
- **Targets.** A `--lines` target in a table view highlights the items holding its rows, and opens their folds.
- **Hidden controls.** The layout toggle is hidden, as it is for prose and images. Comment in the header comments on the file.

### Catalog

`ToolCatalog`'s Product defaults turn `tableView` and `spreadsheetView` on. Engineering's stay off.

### Words

In both vocabularies:

- **The chooser:** `views.table` ("Table"), `views.tableTitle` and `views.spreadsheetTitle`.
- **A `tables` group:**
  - counts: `cells`, `rowsAdded`, `rowsRemoved`, `columnsAdded`, `columnsRemoved`, each with one and other forms;
  - `fold` ("{count} unchanged rows");
  - `noCells`, `noChange`, `formulaChanged`;
  - sheets: `sheetAdded`, `sheetRemoved`, `renamedFrom`, `unchangedSheets`, `notShown`.
- **Fallback lines:**
  - `unreadable`: "This file can't be read as a table ({reason}, line {line}), so its diff shows.";
  - `unreadableWorkbook`: "A version of this workbook can't be read: {reason}.";
  - a text for each `ZipError` and `WorkbookError` reason, such as `encrypted`: "it's protected by a password".

## Verification

- **`node --test web/test/table-diff.test.js web/test/file-kinds.test.js web/test/changes-scroll.test.js`:**
  - `countsText` in both vocabularies, with one and other forms, and '' for none;
  - `shownText` at 199, 200 and 201 characters, and with line breaks;
  - both kinds' switches and choosers;
  - `offersView` for binary and LFS tables and for a text spreadsheet;
  - the three estimates.
- **`swift test --filter ModesTests`:** Product's defaults include both tools; Engineering's don't.
- **`swift run make-fixtures`:** `modes.json` and `settings.json` change only by the defaults.
- **`scripts/build.sh debug`.**
- **Mock-mode review:**
  - `?mock=data&mode=product`, in the one scroll:
    - Fix two claim amounts' grid, with its two-line record;
    - Add a region column's added column;
    - Update the budget's sheets: renamed, added, the formula mark, the date and percent;
    - the breeds TSV;
    - the uncommitted changes with the new CSV.
  - `?mock=data&on=tableView,spreadsheetView`, in Engineering mode's diff pane: the chooser on each file, choosing Lines and back, and the workbook's Info.
  - `?mock=data&mode=product&notes`: the claims note under its record, the workbook note at the top.
  - `?mock=data&mode=product&navigate=<Fix two claim amounts>&file=data/claims.csv&lines=<the two-line record>`: the record highlighted, its fold opened.
  - A long cell and a wide table, at a narrow window.
  - `?mock=book&mode=product` and `?mock`: unchanged from before this step.

## Left to later steps

Settings: steps 6 and 7. Notebooks: steps 8 and 9, which reuse this step's placement under items.

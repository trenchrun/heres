# Step 4: the table model

## Goal

Pure modules turn a CSV or TSV file's whole-file patch, or two workbooks, into what the Table and Spreadsheet views draw. Each sheet becomes merged columns and rows: unchanged, changed with their cells, removed or added, with unchanged stretches folded and counts. Each CSV row maps to the patch rows that show it, so notes, comments and targets can be placed. Nothing is drawn yet.

## Files affected

| File | Change |
|---|---|
| `web/js/csv.js` | New: records of a CSV or TSV text with their lines, and the delimiter rule |
| `web/test/csv.test.js` | New |
| `web/js/table-diff.js` | New: merged columns, rows and folds of two tables; CSV files and workbooks |
| `web/test/table-diff.test.js` | New |
| `web/test/table-diff-bench.test.js` | New: the 4 MiB timing |
| `web/js/prose-diff.js` | Exports `wholeSides`; `proseDiff`'s results unchanged |
| `web/test/prose-diff.test.js` | `wholeSides` |
| `web/js/word-diff.js` | Exports `editScript`, with an optional edit limit |
| `web/test/word-diff.test.js` | `editScript` over strings and over tokens, and its limit |

## Change surface

### `prose-diff.js`

```js
/** @typedef {{ text: string, rows: number[] }} WholeSide   rows[n - 1]: the hunk row showing line n */

/** A whole-file patch's two sides as texts, by rules 1 and 2; null when the patch doesn't hold the whole file, or is binary or a submodule. */
export function wholeSides(file);
```

Each side's text keeps its lines joined by `\n`, a trailing `\r` dropped from each, and ends with `\n` when it isn't empty. An empty side is `{ text: '', rows: [] }`.

### `word-diff.js`

```js
/** Flags the items a shortest edit script removes from `a` and adds from `b`, comparing with ===; null when it needs more than `maxEdits` edits. */
export function editScript(a, b, maxEdits = Infinity);
```

It returns `{ removed: Uint8Array, added: Uint8Array }`, as the existing private function does, which it replaces. The Myers search stops once `d` passes `maxEdits`, so memory stays bounded.

### `csv.js`

```js
/** @typedef {{ number: number, cells: string[], lines: [number, number] }} CsvRecord   number from 1, lines from 1 */

/** The delimiter of a table file's side: a tab for tsv and tab, else a comma, or a semicolon when the first record has more semicolons than commas outside quotes. */
export function csvDelimiter(path, text);
/** Parses a CSV or TSV text into its records; throws a CsvError with the reason and line for an unclosed quote or text after a closing quote. */
export function parseCsv(text, delimiter);

export class CsvError extends Error {}
```

- **Records** follow RFC 4180:
  - fields in double quotes may hold the delimiter, line breaks and doubled quotes;
  - lines end in `\n` or `\r\n`;
  - a final line break doesn't start an empty record;
  - a byte order mark is dropped.
- Blank lines outside quotes are not records. `lines` covers a record's first and last line.
- TSV files read with the same rules: quoting is rare in them, and harmless when absent.

### `table-diff.js`

```js
/** @typedef {{ letter: string, status: 'paired'|'removed'|'added', old: number|null, new: number|null }} Column   indices into each side's cells */
/** @typedef {{ text: string, status: 'same'|'changed'|'removed'|'added', old?: string, formula?: { old: string|null, new: string|null } }} Cell */
/** @typedef {{ kind: 'unchanged'|'changed'|'removed'|'added', number: number, oldNumber: number|null, cells: Cell[], rows: number[] }
             | { kind: 'fold', items: TableItem[] }} TableItem   cells by the merged columns; `number` on the new side, the old for removed rows */
/** @typedef {{ cells: number, rowsAdded: number, rowsRemoved: number, columnsAdded: number, columnsRemoved: number }} Counts */
/** @typedef {{ columns: Column[], header: TableItem|null, items: TableItem[], counts: Counts }} TableDiff */
/** @typedef {{ name: string, oldName: string|null, status: 'unchanged'|'changed'|'renamed'|'added'|'removed', shown: boolean, table: TableDiff|null }} SheetDiff */

/** Merges two tables' rows, each `{ number, cells, formulas?, rows? }`; `rows` are hunk rows, which items carry for placement. */
export function tableDiff(oldRows, newRows);
/** A CSV or TSV file's table from its whole-file patch: `{ whole: false }`, `{ whole: true, error }` naming the side, reason and line, or `{ whole: true, status, table }`. */
export function csvDiff(file, path);
/** Two workbooks' sheets merged, either null for an added or removed file: `{ status, sheets: SheetDiff[] }`. */
export function workbookDiff(oldBook, newBook);
/** Folds a table's items as `foldItems` folds prose, keeping open each row that shows one of the rows in `keep`. */
export function foldRows(items, keep = []);
```

- **`csvDiff`:**
  - It parses `wholeSides(file)`'s sides with each side's own `csvDelimiter`.
  - Each record's `rows` are the hunk rows of its lines on its side; a changed row carries both sides'.
  - `status` is `added` when every item is added, `removed` when every one is removed, else `changed`.
- **`workbookDiff`** pairs sheets by summary rule 10. Each shown pair's `table` is `tableDiff` of its rows, with each `WorkbookRow`'s cells laid out by column number, empty columns as empty strings, and their formulas. A sheet not shown has `table` null.
  - `status` is `unchanged` when the names and the table hold no change.
  - It's `renamed` when only the name differs, and `changed` when the table does.
- **Letters.** A column's `letter` is its new side's column letters, or its old side's for a removed column (`columnLetters` from step 3).
- **Header.** `header` is the paired header rows' item when both sides have one, else null. It never folds.
- **Text.** Cells' `text` is the cell's text as read. Cutting to 200 characters is the view's.

The rules are the summary's **The table diff**.

Intended use, in step 5:

```js
const table = csvDiff(findPatch(parsePatch(diff), change.path), change.path);
```

## Verification

`node --test web/test/csv.test.js web/test/table-diff.test.js web/test/table-diff-bench.test.js web/test/prose-diff.test.js web/test/word-diff.test.js`:

- **`csv`:**
  - commas, tabs, and semicolons sniffed;
  - quoted delimiters, doubled quotes, and line breaks in quotes with the record's two lines;
  - CRLF;
  - a BOM;
  - blank lines;
  - no final line break;
  - each `CsvError` with its line.
- **`word-diff`:**
  - `editScript` on arrays of strings;
  - `null` past `maxEdits`;
  - `diffTokens` and `editSegments` unchanged.
- **`prose-diff`:** `wholeSides` for an added, a deleted and a changed file, CRLF, and a patch with two hunks (null); every existing test passes unchanged.
- **`table-diff`, on small tables,** each rule:
  - header detection: a numeric header and duplicate header texts aren't headers;
  - columns by header, a renamed header paired by position within its group, removed and added columns and their place;
  - columns by position without headers;
  - unchanged rows; a changed row; a row inserted before a changed one; the 50-row look-ahead;
  - the 2,000-edit limit pairing by position;
  - removed rows' order;
  - a formula changed with the same value;
  - counts;
  - folds: start, middle, end, exactly four, a kept row;
  - an added and a deleted file;
  - sheets: renamed by `sheetId`, added, removed, not shown, unchanged.
- **`table-diff`, on the `data` set's recorded patches and contents:**
  - Fix two claim amounts: two changed cells, one removed row, two added rows, and the two-line record's rows;
  - Add a region column: the added column in its place, no row marked changed except the one edited;
  - Fix a breed and scale the deploy: one TSV cell;
  - Update the budget: the changed number, date and percent, the formula change, the added row, `Notes` renamed `Assumptions`, `Q3` added.
- **`table-diff-bench`:** a generated 4 MiB CSV (about 50,000 records of 8 columns), with one record in 100 changed, goes through `csvDiff` and `foldRows` in under 500 ms. It takes the fastest of three runs after a warm-up. If it can't, step 5's CSV limit is lowered until a file at the limit passes, and the summary follows.

## Left to later steps

Drawing the grid, placement, targets and every text: step 5.

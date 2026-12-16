# Step 3: the zip, XML and workbook readers

## Goal

Pure modules read an `.xlsx` file's bytes into sheets of cell texts and formulas: a zip reader, an XML tokenizer and tree, and the workbook reader on top of them. `document-renderers` (5.2) reuses the zip and XML readers for Word and PowerPoint files. Nothing is drawn yet.

## Files affected

| File | Change |
|---|---|
| `web/js/zip.js` | New: entries of a zip, and an entry's bytes or text |
| `web/test/zip.test.js` | New |
| `web/js/xml.js` | New: an XML tokenizer and a tree builder |
| `web/test/xml.test.js` | New |
| `web/js/workbook.js` | New: an `.xlsx` read into sheets |
| `web/test/workbook.test.js` | New |
| `web/test/workbook-bench.test.js` | New: the timing at `MAX_CELLS` |

## Change surface

### `zip.js`

```js
/** @typedef {{ name: string, method: 0|8, crc: number, compressedSize: number, size: number, offset: number }} ZipEntry */
/** @typedef {{ bytes: Uint8Array, entries: Map<string, ZipEntry> }} Zip */

/** Reads a zip's central directory; throws a ZipError naming what was expected, for a file that isn't a zip or uses what Heres doesn't read. */
export function readZip(bytes);
/** An entry's bytes, inflated and checked; rejects with a ZipError for a missing entry, a size over `limit`, a bad CRC or a failed inflate. */
export async function entryBytes(zip, name, limit);
/** An entry's bytes decoded as UTF-8, a byte order mark dropped; rejects as `entryBytes` does. */
export async function entryText(zip, name, limit);

/** An error reading a zip: `reason` is one of the keys below, `entry` the entry's name when it concerns one. */
export class ZipError extends Error {}
```

`ZipError.reason`, which the views' words name:

| Reason | When |
|---|---|
| `notZip` | No end of central directory in the last 65,557 bytes, or a header's signature is wrong |
| `zip64` | A size, offset or count is at its Zip64 marker |
| `split` | The archive spans disks |
| `encrypted` | An entry's general-purpose flag bit 0 is set |
| `method` | A compression method other than 0 or 8 |
| `missing` | No entry by that name |
| `tooLarge` | An entry's declared size, or its inflated bytes so far, pass `limit` |
| `corrupt` | The inflated size or CRC-32 differs from the directory's, or inflating fails |

- Inflating reads exactly `compressedSize` bytes from the data offset through `new DecompressionStream('deflate-raw')`. It stops reading once the output passes `limit`.
- Entry names are decoded as UTF-8.

Intended use, in `workbook.js`:

```js
const zip = readZip(bytes);
const workbook = parseXml(await entryText(zip, 'xl/workbook.xml', budget.take()));
```

### `xml.js`

```js
/** @typedef {{ type: 'open', name: string, prefix: string|null, attributes: Map<string, string>, selfClosing: boolean }
             | { type: 'close', name: string, prefix: string|null } | { type: 'text', text: string }} XmlToken */
/** @typedef {{ name: string, prefix: string|null, attributes: Map<string, string>, children: (XmlElement|string)[] }} XmlElement */

/** Yields a document's tokens in order: names without their prefix, attributes by their qualified name, text with references decoded. */
export function* xmlTokens(text);
/** Builds a document's root element from its tokens; throws an XmlError naming what was expected and the line for malformed input. */
export function parseXml(text);
/** The text of an element's descendants in document order. */
export function textOf(element);

export class XmlError extends Error {}
```

- **Read:**
  - the XML declaration and processing instructions, skipped;
  - comments, skipped;
  - CDATA, as text;
  - start, end and empty-element tags, attributes in single or double quotes;
  - the five predefined entities, and decimal and hexadecimal character references.
- **Refused, with an `XmlError`:**
  - a `DOCTYPE`, so no entity is defined or expanded;
  - an undefined entity;
  - an end tag that doesn't match its start tag;
  - an unclosed element;
  - text or a second element after the root;
  - a `<` inside an attribute value.
- `xmlTokens` checks names and nesting as it goes, so callers that stream a large part, such as a worksheet, get the same refusals without building a tree.

### `workbook.js`

```js
/** @typedef {{ text: string, formula: string|null }} WorkbookCell */
/** @typedef {{ number: number, cells: Map<number, WorkbookCell> }} WorkbookRow   column numbers from 1 */
/** @typedef {{ name: string, sheetId: string, shown: true, rows: WorkbookRow[], columns: number } | { name: string, sheetId: string, shown: false }} Sheet */
/** @typedef {{ sheets: Sheet[] }} Workbook */

/** The most bytes a workbook's parts inflate to, together, and the most cells it holds. */
export const MAX_INFLATED = 100 * 1024 * 1024;
export const MAX_CELLS = 200_000;

/** Reads an `.xlsx` file's bytes into its sheets in workbook order; rejects with a WorkbookError naming the reason. */
export async function readWorkbook(bytes);
/** A column's letters from its number from 1: 1 → A, 27 → AA. */
export function columnLetters(number);

export class WorkbookError extends Error {}
```

- `WorkbookError.reason` is the `ZipError`'s or `XmlError`'s reason, or one of:
  - `notWorkbook`: no `xl/workbook.xml`, or a sheet's relationship missing;
  - `tooManyCells`: over `MAX_CELLS`;
  - `tooLarge`: over `MAX_INFLATED`.
- A row lists only the cells it holds, empty ones left out. Rows without a cell are left out. `columns` is the highest column number with a cell.
- Cell references come from each `c`'s `r`. A `c` without one takes the next column after the previous cell, and a `row` without `r` the next row number.
- Worksheets and shared strings stream through `xmlTokens`, never `parseXml`. The workbook, relationships and styles parts use `parseXml`.

The reading rules are the summary's **Reading a workbook**.

## Verification

`node --test web/test/zip.test.js web/test/xml.test.js web/test/workbook.test.js web/test/workbook-bench.test.js`. Tests build zips with Node's `zlib.deflateRawSync` and a small test helper writing the zip structure.

- **`zip`:**
  - stored and deflated entries;
  - a UTF-8 name;
  - an empty entry;
  - each `ZipError` reason, `tooLarge` refused both by declared size and by an entry whose declared size lies, and `corrupt` by CRC and by truncated data;
  - the recorded `reports/budget.xlsx`'s entries, from the `data` set's `content` replies.
- **`xml`:**
  - tokens for each construct;
  - prefixes split from names;
  - attributes with both quotes;
  - entity and character references;
  - CDATA;
  - each refusal, with its line;
  - `textOf` over nested elements.
- **`workbook`, on small workbooks built in the test:**
  - each cell type of rule 3, rich shared strings with a phonetic run left out, an inline string;
  - each date format kind: built-in, custom, time only, date and time; the 1904 system; serials 59, 60 and 61 in the 1900 system;
  - percent formats with and without decimals;
  - a General number: `0.1 + 0.2` shows `0.3`;
  - a formula with and without a cached value;
  - a chart sheet named and not shown;
  - a strict-namespace workbook;
  - cells without `r`;
  - each `WorkbookError` reason;
  - `columnLetters` for 1, 26, 27, 702, 703 and 16,384.
- **`workbook`, on the recorded budget workbook:**
  - Start the data folder's two sheets, their dates, percent and formula;
  - Update the budget's renamed and added sheets.
- **`workbook-bench`:** a generated workbook of `MAX_CELLS` cells (40,000 rows of 5 columns, shared strings and numbers, deflated) goes through `readWorkbook` in under 1,000 ms. It takes the fastest of three runs after a warm-up, like the prose benchmark. If it can't, this step lowers `MAX_CELLS` until a workbook at the limit passes, and the summary's limit follows.

## Left to later steps

Pairing sheets, columns and rows: step 4. Drawing them, and the words for each reason: step 5.

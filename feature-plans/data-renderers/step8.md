# Step 8: the notebook model

## Goal

Pure modules turn a notebook's whole-file patch into what the Notebook view draws. That's its cells, unchanged, changed, removed or added, with unchanged stretches folded. A changed cell carries its source's prose diff or line rows and its outputs' changes, and every cell carries the patch rows of its JSON lines. A text-patch module builds a whole-file patch from two texts. It serves a cell's source here, and Word documents' text in `document-renderers`. Nothing is drawn yet.

## Files affected

| File | Change |
|---|---|
| `web/js/text-patch.js` | New: a whole-file patch from two texts |
| `web/test/text-patch.test.js` | New |
| `web/js/notebook.js` | New: nbformat 4 into cells and outputs, with each cell's lines |
| `web/test/notebook.test.js` | New |
| `web/js/notebook-diff.js` | New: the merged cells, sources, outputs, folds and counts |
| `web/test/notebook-diff.test.js` | New |
| `web/test/notebook-diff-bench.test.js` | New: the 10 MiB timing |
| `web/js/words.js` | The notebook counts' texts in both vocabularies |

## Change surface

### `text-patch.js`

```js
/** A file as `parsePatch` gives it, with one hunk holding both whole texts, its lines from the shortest edit script of their lines; none when both are empty. */
export function textPatch(oldText, newText);
```

- Lines split on `\n`, a trailing `\r` dropped.
- A text without a final line break marks its last line `noNewline`, as git does.
- The hunk's starts and counts are as `git diff -U1000000` writes them, so `proseDiff`, `wholeSides`, `unifiedRows` and `pairLines` take it as they take a recorded patch.

### `notebook.js`

```js
/** @typedef {{ kind: 'stream', name: 'stdout'|'stderr', text: string } | { kind: 'image', type: string, base64: string }
             | { kind: 'markdown', text: string } | { kind: 'text', text: string } | { kind: 'error', name: string, value: string, traceback: string }
             | { kind: 'unshown', reason: 'html'|'type', type: string|null }} Output */
/** @typedef {{ id: string|null, type: 'markdown'|'code'|'raw', source: string, count: number|null,
               attachments: Map<string, { type: string, base64: string }>, outputs: Output[], lines: [number, number] }} Cell */
/** @typedef {{ language: string|null, cells: Cell[] }} Notebook */

/** Parses a notebook's JSON through `parseJsonDocument`; throws a NotebookError: `json` with its line, `version` for nbformat other than 4, or `format`. */
export function parseNotebook(text);
/** An output's content as one string, for equality and edit scripts: its kind and text, or its image type and data. */
export function outputKey(output);
/** The `data:` URL of a Markdown cell's `attachment:<name>` image source, or null when `src` isn't one or the cell has no such attachment. */
export function attachmentUrl(cell, src);

export class NotebookError extends Error {}
```

- **Shape.** `format` names the first field that isn't of nbformat 4's shape: `cells` not a list, a cell without `cell_type` or `source`, or an output without `output_type`.
- **Text fields.** `source`, stream `text` and every text MIME value may be a string or a list of strings, joined.
- **Language:** `metadata.language_info.name`, else `metadata.kernelspec.language`, else null.
- **Outputs:**
  - `stream`: consecutive streams of the same name merge into one.
  - `display_data` and `execute_result`: the first type of their `data` in this order becomes the output:

    | Types | Output |
    |---|---|
    | `image/png`, `image/jpeg`, `image/gif` | `image`, its base64 with whitespace removed |
    | `image/svg+xml` | `image`, its text encoded as base64 of its UTF-8 bytes |
    | `text/markdown` | `markdown` |
    | `text/plain`, `application/json` (pretty-printed) | `text` |
    | only `text/html` beside types not above | `unshown`, `html` |
    | none of these | `unshown`, `type`, naming its first type |

  - `error`: `ename`, `evalue`, and the traceback joined by line breaks, without ANSI escape sequences (`ESC [ … letter`).
- **Attachments.** A Markdown cell's `attachments` map each name to its first image type's data.
- **Lines.** A cell's `lines` are its JSON object's, from the tree.

### `notebook-diff.js`

```js
/** @typedef {{ kind: 'prose', prose: ReturnType<typeof proseDiff> } | { kind: 'lines', file: object }} SourceDiff */
/** @typedef {{ kind: 'unchanged'|'removed'|'added', output: Output }
             | { kind: 'changed', old: Output, new: Output, segments: Segment[]|null }} OutputItem   images pair with segments null */
/** @typedef {{ kind: 'unchanged', cell: Cell, outputs: OutputItem[], rows: number[] }
             | { kind: 'changed', old: Cell, new: Cell, source: SourceDiff|null, outputs: OutputItem[], rows: number[] }
             | { kind: 'removed'|'added', cell: Cell, rows: number[] }
             | { kind: 'fold', items: NotebookItem[] }} NotebookItem */
/** @typedef {{ cellsChanged: number, cellsAdded: number, cellsRemoved: number, outputsChanged: number }} NotebookCounts */

/** A notebook's merged cells from its whole-file patch: `{ whole: false }`, `{ whole: true, error }` naming side and reason,
    or `{ whole: true, status, metadataOnly, language, items, counts }`. */
export function notebookDiff(file);
/** Folds a notebook's items as `foldItems` folds prose, keeping open each cell that shows one of the rows in `keep`. */
export function foldCells(items, keep = []);
/** The counts line in the window's words, such as "2 cells changed, 1 added, 1 output changed"; '' when nothing changed. */
export function countsText(counts, words);
```

- **Reading.** It parses `wholeSides(file)`'s sides.
- **Status and language.** `status` is `added`, `removed` or `changed`, as for prose. `language` is the new side's, else the old's.
- **Sources.** A changed pair's `source` is null when only its outputs changed.
  - For Markdown cells, it's `prose`: `proseDiff(textPatch(old, new), 'markdown')`.
  - For code and raw cells, it's `lines`: the `textPatch` file.
  - A cell whose type changed shows as removed and added, so its `source` never mixes types.
- **Outputs.** An unchanged cell's `outputs` are all `unchanged`. A changed cell's follow rule 5. `counts.outputsChanged` counts changed, removed and added outputs.
- **Only run counts and metadata.** `metadataOnly` is true when every item is unchanged but the sides' texts differ.
- **Rows.** Each item's rows are the hunk rows of its cells' `lines` on their sides.

The rules are the summary's **The notebook diff**.

Intended use, in step 9:

```js
const notebook = notebookDiff(findPatch(parsePatch(diff), change.path));
```

### Words

In both vocabularies, a `notebooks` group: `cellsChanged`, `cellsAdded`, `cellsRemoved` and `outputsChanged`, each with one and other forms.

## Verification

`node --test web/test/text-patch.test.js web/test/notebook.test.js web/test/notebook-diff.test.js web/test/notebook-diff-bench.test.js`:

- **`text-patch`:**
  - equal texts (all context);
  - an added and a removed text;
  - an edit in the middle;
  - no final line break on either side;
  - CRLF;
  - both empty.
  - For the `book` set's recorded whole-file patches of `chapters/01-arrival.md` and `notes.txt`:
    - `wholeSides(textPatch(old, new))` gives the same sides as the recorded patch;
    - it removes and adds no more lines than git's.
- **`notebook`:**
  - source as a string and as a list;
  - each output row of the table, SVG's base64 included;
  - merged streams;
  - ANSI removed from a traceback;
  - attachments, and `attachmentUrl` for a present, a missing and a percent-encoded name, and for a source that isn't an attachment;
  - the language from either place;
  - cells' lines;
  - each `NotebookError`: invalid JSON with its line, nbformat 3, a cell without `source`;
  - `outputKey` equal for equal outputs and different across kinds.
- **`notebook-diff`, on small notebooks:**
  - pairing by `id`, and by order when an id is missing or repeated;
  - the similarity pairing and its 20,000-character cap;
  - a type change;
  - run counts and metadata ignored, and `metadataOnly`;
  - a Markdown source's prose items;
  - a code source's file;
  - outputs: unchanged, an image pair, a text pair with segments, a stream added, an error removed;
  - the order rule;
  - folds: start, middle, end, exactly four, a kept row;
  - an added and a deleted notebook;
  - counts and `countsText` in both vocabularies.
- **`notebook-diff`, on the `data` set's recorded Rerun the claims analysis:**
  - the edited Markdown cell's prose;
  - the code cell's lines;
  - the chart's image pair;
  - the added and removed cells;
  - the other cells unchanged despite their run counts;
  - the cells' rows.
- **`notebook-diff-bench`:** a generated 10 MiB notebook goes through `notebookDiff` and `foldCells` in under 500 ms. It has 300 cells, 40 of them with a 200 KB PNG output, and 5 cells changed. It takes the fastest of three runs after a warm-up. If it can't, step 9's limit is lowered until a notebook at the limit passes, and the summary follows.

## Left to later steps

Drawing cells and outputs, the image loader for attachments, and every other text: step 9.

# Step 3: the prose model

## Goal

Pure modules turn a file's whole-file patch into what Rendered Markdown and Reading view draw. That's one sequence of blocks, unchanged, changed with their inline changes, removed or added, with unchanged stretches folded. Each patch row maps to the block that shows it, so notes, comments and targets can be placed. A file-kinds module names each file's kind, its view's switch, its image type, and whether its chooser shows. Nothing is drawn yet.

## Files affected

| File | Change |
|---|---|
| `web/js/file-kinds.js` | New: kinds, their switches, image types, whether the chooser shows |
| `web/test/file-kinds.test.js` | New |
| `web/js/markdown.js` | Exports its inline parser, with document features behind an option; `parseMarkdown`'s output unchanged |
| `web/js/markdown-document.js` | New: Markdown documents as leaf blocks with containers and source lines |
| `web/test/markdown-document.test.js` | New |
| `web/js/word-diff.js` | Exports `MIN_SIMILARITY` and `editSegments` |
| `web/test/word-diff.test.js` | `editSegments` |
| `web/js/prose-diff.js` | New: the merged blocks, inline segments, folds, rows to items |
| `web/test/prose-diff.test.js` | New |
| `web/test/prose-diff-bench.test.js` | New: the 1 MiB timing |
| `web/test/helpers.js` | `recordedDiff` takes `{ full }` |

## Change surface

### `file-kinds.js`

```js
/** @typedef {'markdown'|'text'|'image'|'svg'|'other'} Kind */

/** The kind of a change's file from its path's extension, ignoring case: the new path, or the old one for a deletion. */
export function fileKind(change);
/** The switch that shows a kind with its view: renderedMarkdown, readingView, imageCompare, svgCompare, or null for other. */
export function viewTool(kind);
/** The MIME type of an image or SVG path, by extension, or null. */
export function imageType(path);
/** Whether a change's header offers its kind's view, from `classify`'s result: never for other, submodules, LFS pointers, repositories, or binary Markdown and text. */
export function offersView(kind, result);
```

The extensions are the summary's table. The image types:

| Extensions | Type |
|---|---|
| `png` | `image/png` |
| `jpg`, `jpeg` | `image/jpeg` |
| `gif` | `image/gif` |
| `webp` | `image/webp` |
| `bmp` | `image/bmp` |
| `ico` | `image/x-icon` |
| `tif`, `tiff` | `image/tiff` |
| `avif` | `image/avif` |
| `heic`, `heif` | `image/heic` |
| `svg` | `image/svg+xml` |

### `markdown.js`

```js
/** Parses a block's inline text into runs; `document` adds links, images, strikethrough, autolinks, hard breaks and entities, resolving reference links in `references`. */
export function parseInline(text, { document = false, references = new Map() } = {});
```

- `parseMarkdown` keeps calling it without `document`, so notes render as today.
- A run gains, in document mode only, optional fields beside `text`, `code`, `strong` and `em`:
  - `strike: true`;
  - `link: '<address>'`;
  - `image: { src, title }`, with `text` as its alt text;
  - `break: true` for a hard break.
- Soft line breaks become spaces in document mode.

### `markdown-document.js`

```js
/** @typedef {{ type: 'quote' } | { type: 'list', ordered: boolean, start: number } | { type: 'item', task: 'open'|'done'|null }
             | { type: 'table', align: ('left'|'center'|'right'|null)[] }} Container */
/** @typedef {{ type: 'heading', level: number, runs: Run[] } | { type: 'paragraph', runs: Run[] } | { type: 'code', info: string, text: string }
             | { type: 'rule' } | { type: 'frontMatter', text: string } | { type: 'html', text: string }
             | { type: 'row', header: boolean, cells: Run[][] }} LeafContent */
/** @typedef {LeafContent & { containers: Container[], lines: [number, number] }} Leaf */

/** Parses a Markdown document into its leaf blocks, outermost container first, each with its first and last source line from 1. */
export function parseDocument(text);
```

The subset (a decision; everything else shows as text):

| Construct | Leaf or container |
|---|---|
| ATX and setext headings, levels 1 to 6 | `heading` |
| Paragraphs | `paragraph` |
| Fenced (backticks or tildes, with an info string) and indented code | `code` |
| Thematic breaks | `rule` |
| YAML front matter: `---` on line 1 to the next `---` | `frontMatter` |
| HTML blocks: a line starting with `<` and a tag name or comment, up to a blank line | `html`, shown as text |
| Block quotes, nested | `quote` container |
| Bullet and ordered lists, nested by indentation; each item's paragraphs are leaves inside its `item` | `list` and `item` containers |
| Task items, `[ ]` and `[x]` | the `item` container's `task` |
| GitHub tables: header row, delimiter row with alignment, body rows | `row` leaves in a `table` container; the delimiter row belongs to the header row's lines |
| Link reference definitions | no leaf; used by reference links |

A leaf's `lines` cover its source lines, its markers and fences included, and no blank lines around it.

### `word-diff.js`

```js
/** The share of characters two texts must keep to be paired, as `pairLines` uses it. */
export const MIN_SIMILARITY = 0.4;
/** Splits two texts into ordered equal, delete and insert segments from their token diff, with each segment's offsets on its side. */
export function editSegments(oldText, newText);
```

### `prose-diff.js`

```js
/** @typedef {{ op: 'equal'|'delete'|'insert', runs: Run[] }} Segment */
/** @typedef {{ kind: 'unchanged', block: Leaf, rows: number[] }
             | { kind: 'changed', old: Leaf, new: Leaf, segments: Segment[] | null, cells: Segment[][] | null, formatting: boolean, rows: number[] }
             | { kind: 'removed' | 'added', block: Leaf, rows: number[] }
             | { kind: 'fold', items: Item[] }} Item */

/** Merges a file's old and new blocks from its whole-file patch; `{ whole: false }` when the patch doesn't hold the whole file. */
export function proseDiff(file, kind);
/** Folds the unchanged stretches more than two blocks from a change, keeping open each block that shows one of the rows in `keep`. */
export function foldItems(items, keep);
/** The index of the item showing a hunk row, else of the nearest item before it, else 0. */
export function itemOfRow(items, row);
```

- `proseDiff` returns `{ whole: true, status, items }`. `status` is `added` when every item is added, `removed` when every item is removed, else `changed`.
- `rows` are indices into the hunk's `lines`: each block's own rows, both sides' for a changed pair. Blank lines belong to no item.
- `segments` is null for a pair that compares cell by cell, and `cells` is null otherwise.
- `formatting` is true when a pair's plain text is equal but its source lines aren't.
- Plain-text documents are parsed here: a paragraph is a run of non-blank lines, kept as one `paragraph` leaf whose single run holds the lines joined by newlines.

Intended use, in step 4:

```js
const prose = proseDiff(findPatch(parsePatch(diff), change.path), fileKind(change));
```

### The algorithm (the decision)

1. **Whole file.** The patch has no hunk, or one hunk whose `oldStart` and `newStart` are 1, or 0 for an empty side. Otherwise the result is `{ whole: false }`.
2. **Sides.** The old side is the context and removed lines, the new side the context and added lines, each line keeping its row and line number. A trailing `\r` is dropped from each line.
3. **Blocks.** Each side is parsed into leaves: `parseDocument` for Markdown, paragraphs for text. Each leaf's rows are the rows of its lines.
4. **Groups.** Every context row joins the old leaf and the new leaf holding it. The joined leaves form groups, ordered by their first row.
5. **Within a group.** One old and one new leaf are `unchanged` when their source lines are equal, else `changed`. A larger group pairs its old and new leaves in order, k-th with k-th; the extra leaves are `removed` or `added`.
6. **Between groups.** The leaves in no group, between two consecutive groups, pair in order, the k-th old with the k-th new. They pair when their types match and `diffTokens`' similarity is at least `MIN_SIMILARITY`. The rest are `removed` or `added`.
7. **Inline changes.** A pair's `segments` come from `editSegments` over the two leaves' plain text: their runs' text in document mode, or the paragraph's lines. Each segment's runs are cut from its side's runs at the segment's offsets, equal segments taking the new side's.
   - A whitespace-only difference is an equal segment.
   - Rows with the same cell count compare cell by cell into `cells`. Other rows don't pair, and show as `removed` and `added`.
   - A code block's segments come from its code text.
   - A leaf over 20,000 characters doesn't pair.
8. **Order.** Items follow the groups in order. Between and inside groups, pairs come first, then removed leaves, then added ones.
9. **Folds.** In each run of unchanged items, the items more than two from a non-unchanged item, or from the run's open end at the document's start or end, fold into one `fold` item, when that hides at least four. A fold holding a kept row splits around that item, and each part folds only if it still hides at least four. A document with no change folds nothing.

## Verification

`node --test web/test/file-kinds.test.js web/test/markdown-document.test.js web/test/markdown.test.js web/test/word-diff.test.js web/test/prose-diff.test.js web/test/prose-diff-bench.test.js`:

- **`file-kinds`:**
  - each extension's kind, ignoring case;
  - a deletion's kind from its old path, and a rename's from its new path;
  - each kind's switch and each image type;
  - `offersView` for each `classify` state.
- **`markdown-document`:**
  - each construct in the table, with its containers and lines;
  - nested quotes and lists;
  - a task item;
  - a table's alignment;
  - front matter only on line 1;
  - HTML as text, and a `<script>` line as an `html` leaf's text;
  - reference links resolved;
  - an unclosed fence running to the end;
  - CRLF input giving the same leaves.
- **`markdown`:** the existing tests pass unchanged; `parseInline` in document mode gives links, images, strikethrough, autolinks, hard breaks and entities.
- **`word-diff`:** `editSegments`' order and offsets; its segments join back to each side's text.
- **`prose-diff`, on small patches:**
  - each rule above: whole file or not, unchanged, changed, removed, added;
  - a split paragraph;
  - a rewritten paragraph under the similarity threshold;
  - a type change;
  - table rows with equal and with different cell counts;
  - a code block;
  - formatting only;
  - a rewrap with no word change, giving no marked segment;
  - CRLF;
  - an added and a deleted file's status;
  - `itemOfRow` for a block's rows and for a blank line;
  - folds at the start, the middle and the end, a stretch of exactly four, and a kept row splitting a fold.
- **`prose-diff`, on the `book` set's recorded whole-file patches** (with `recordedDiff(…, { full: true })`):
  - Tighten the opening chapter: the second paragraph changed with its word segments, the rewrapped third unchanged in its words, the fifth removed, the new one added, the bold word marked as formatting;
  - Revise chapter two: the table cell, the added row, the checked task and the heading;
  - Fix a date in the appendix: one changed item and two folds;
  - `notes.txt` in Tighten the opening chapter.
- **`prose-diff-bench`:** a generated 1 MiB Markdown document with a change every 50 paragraphs goes through `proseDiff` and `foldItems` in under 300 ms. Like the timeline's benchmark, it takes the fastest of three runs after a warm-up.

## Left to later steps

Drawing the blocks, the chooser and its texts, and placing notes, comments and targets: step 4. Images inside Markdown: step 5.

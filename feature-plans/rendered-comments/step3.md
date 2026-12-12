# Step 3 — The prose comments model

## Goal

The pure decisions behind comments on rendered Markdown and Reading view, tested under node:

- what a text selection becomes;
- what Undo this and Keep this send;
- where a comment's quote is in a document now;
- how cards stack in the margin.

`review.js` learns to place page comments at the top and to cut quotes. Step 4 draws all this.

## Files affected

| File | Change |
|---|---|
| `web/js/prose-comments.js` | New: the selection rule, changes, side texts, finding quotes, placement in prose, stacking |
| `web/js/review.js` | Quote normalization and cutting; page comments located at the top; their label |
| `web/js/words.js` | `review.selectText`, `undoChange`, `keepChange` and `onPage`, in both vocabularies |
| `web/test/prose-comments.test.js` | New: each rule on small patches and on the `book` set |
| `web/test/review.test.js` | Page comments' placement and label; quote cutting |

## Change surface

### Text and quotes (`review.js`)

```js
/** A quote as comments carry it: whitespace runs as one space, trimmed, cut at the last space before 1,000 code units with "…"; '' when blank. */
export function quoteText(raw)
/** A text cut to `limit` UTF-16 code units, the last kept character followed by "…" when cut. */
export function cutText(text, limit)

const quote = quoteText(selection.toString());
```

- A quote is cut at its last space before 1,000 code units. When it has no space there, it's cut at 999. "…" follows either way.
- `MAX_QUOTE` (1,000) and `MAX_ELEMENT_FIELD` (500) are exported. They match step 1's limits.

### Page comments in other views (`review.js`)

- `locateComment(file, comment)` returns `{ state: 'page' }` for a comment with `page`.
- `placeComments` puts that state at the top.
- `commentLabel` names a page comment by `words.review.onPage`, such as "Page /plans.html · lines 12–14", or without lines.

### Side texts

This is a decision, as the summary's "Finding a quote in prose" states:

- **An item's text on a side** comes from its leaf, whitespace runs as one space, trimmed:
  - paragraphs and headings: their runs' texts, with a break as a space and images left out;
  - code, front matter and HTML blocks: their `text`;
  - a table row: its cells' texts joined by one space;
  - a rule: no text.
- **A changed item** joins its `equal` segments with its `insert` segments on `new`, or its `delete` segments on `old`. A changed table row does the same in each cell.
- **The side's text** is the side's items in order, joined by one space. Unchanged items are on both sides, removed ones on `old` only, and added ones on `new` only.

```js
/** An item's text on a side, normalized as quotes are; null when the item isn't on that side. */
export function itemText(item, side)
/** The side's text, and each item's span in it. */
export function sideText(items, side) // → { text, spans: [{ item, start, end }] }
```

### The selection rule

The view gives the selected characters as runs in document order. Each run carries its item's index in `prose.items` and whether it's deleted text: a `delete` segment of a changed item, or a removed item.

```js
/** @typedef {{ item: number, deleted: boolean, text: string }} SelectedRun */

/** A selection's comment fields: quote, side, lines and diffLines; or the notice refusing it. */
export function selectionFields(items, file, runs, words) // → { fields } | { refused }

const result = selectionFields(model.items, shown.file, view.selectedRuns(), state.words);
```

1. **The side** is `old` when every run is deleted text, else `new`.
2. **The quote** is `quoteText` of the side's runs joined: `new` leaves out deleted runs, and `old` keeps only them.
3. **An empty quote** refuses with `words.review.selectText`: "Select text to comment on it."
4. **The quote's items** are the items of the runs kept. Their `rows`, as positions in hunk 0, give `diffLines` through `selectedLines`. `lines` is `lineRange(diffLines, side)`.
5. **A truncated `selectedLines`** refuses with the line-selection notice: "Select at most 400 lines to comment on them."

### Changes: Undo this and Keep this

- **What a change is:**
  - in a changed item, each maximal run of adjacent `delete` and `insert` segments, by segment index;
  - in a changed table row, each cell's runs alike;
  - a removed or added item, as one change.

  Only a file whose prose status is `changed` has changes. An added or deleted file has none.
- **Its quote:** the inserted text on `new` when the change inserts any, else the deleted text on `old`.
- **Its `lines` and `diffLines`:** from the item's rows, as in the selection rule.
- **Its text:** `words.review.undoChange` ("Undo this change.") or `words.review.keepChange` ("Keep this change."). Both vocabularies use the same texts.

```js
/** The changes an item shows, each a span of its segments (or a cell's), or the whole item. */
export function changesOf(item) // → [{ cell: number | null, start: number, end: number } | { whole: true }]
/** A change's draft: its fields and text, for 'undo' or 'keep'. */
export function changeDraft(items, file, at, change, action, words) // → { fields, text }
```

### Finding a quote

This is a decision, as the summary's "Finding a quote in prose" states:

1. **Near its lines.** A comment with `diffLines` has its lines located by `locateComment`. When they're `inPlace` or `moved`, the quote is searched in the text of the items holding those lines (`itemOfRow` of each line's row), on the comment's side.
2. **Anywhere.** Otherwise, or when it isn't found there, the quote is searched in `sideText(items, side)`. The match whose first item's leaf starts nearest the comment's first line wins (`lines.start` against the leaf's `lines[0]`), the earlier on a tie.
3. **On another version.** With `{ elsewhere: true }`, the search covers `sideText(items, 'new')` and the first match wins. Step 8 uses this.
4. **Matching.** A quote ending in "…" matches by its text before the "…". Matching is exact, and case counts.
5. **Found** gives ranges in each item's text: one range per item the match covers. **Not found** gives `changedSince`.

```js
/** Where a comment's quote is in a prose document now. */
export function locateQuote(items, file, comment, { elsewhere = false } = {})
// → { state: 'found', ranges: [{ item, start, end }] } | { state: 'changedSince' }
```

### Placement in prose

```js
/** A prose file's comments: those at the top, and those beside items, with their highlight ranges. */
export function placeProseComments(items, file, comments, rows)
// → { top: [{ comment, located }], beside: [{ comment, located, item, ranges }] }
```

- **Comments with a quote** go beside the first item of their found ranges, or at the top as `changedSince`.
- **Line comments** go beside the item that today's placement puts them under: `placeComments` rows mapped by `itemOfRow`. They have no ranges.
- **File comments, page comments and outdated ones** go at the top.
- **Order:** `beside` keeps the order of `comments`, which the caller gives in step order.

### Stacking

This is a decision, as the summary's "The margin's stacking" states:

```js
/** Cards' tops in the margin: each at its anchor, or `gap` px below the card above when they'd overlap. */
export function stackCards(entries, gap = 8) // entries: [{ key, anchor, height }] in caller order → Map(key → top)
```

- Entries sort stably by `anchor`, so the caller's order settles ties.
- The editor's key is `null`.

## Verification

`node --test`:

- `prose-comments.test.js`, on small patches built with `diff-parse.js`:
  - item and side texts: breaks, images, tables, code, rules, changed items on each side;
  - the selection rule: one paragraph; across two items; deleted words left out on `new`; only deleted words or a removed block giving `old`; a table cell; an empty selection refused; 400 lines refused; a long quote cut;
  - changes: adjacent delete and insert as one; separate runs as separate changes; removed and added items as one each; none in an added file; each action's text and quote side;
  - finding a quote: in place; moved; near its lines when it appears twice; the nearest of two matches elsewhere; on another version, the first match; a cut quote; changed since;
  - placement: each kind of comment's place and order;
  - stacking: no overlap; overlap pushing down; ties kept in caller order.
- `prose-comments.test.js`, on the `book` set's whole-file patches: a quote taken from a chapter's changed paragraph is found again in that patch, on both sides.
- `review.test.js`: `quoteText` and `cutText` bounds; a page comment at the top with its label in both vocabularies.

## Left for later

- Drawing the margin, highlights and Undo/Keep, and collecting `SelectedRun`s from the DOM: step 4.

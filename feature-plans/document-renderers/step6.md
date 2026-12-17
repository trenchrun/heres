# Step 6: the slides and PDF models

## Goal

Pure modules turn two decks into the slides the Slides view draws, and two `pdf` replies into the pages the PDF view draws. Each is unchanged, changed, removed or added, folded, and counted. Both pair their items as notebook cells pair by order, through a module the notebook model now shares. Nothing is drawn yet.

## Files affected

| File | Change |
|---|---|
| `web/js/paired-sequence.js` | New: the notebook's pairing by order, for any keyed items |
| `web/test/paired-sequence.test.js` | New |
| `web/js/notebook-diff.js` | Pairs by order through `pairedSequence`; its results unchanged |
| `web/js/pptx.js` | New: a deck's slides, each its content's and notes' leaves |
| `web/test/pptx.test.js` | New |
| `web/js/slides-diff.js` | New: the merged slides, folds and counts |
| `web/test/slides-diff.test.js` | New |
| `web/test/slides-diff-bench.test.js` | New: the 500-slide timing |
| `web/js/pdf-diff.js` | New: `pdf` replies read, pages merged, folds, counts and drawing widths |
| `web/test/pdf-diff.test.js` | New |
| `web/js/words.js` | The slides' and pages' counts, in both vocabularies |

## Change surface

### `paired-sequence.js`

```js
/** Each shown item as [old index, new index], null on the side it lacks: equal keys kept by the shortest edit script; between kept items,
    removed and added ones pair in order while `alike(oldIndex, newIndex)`, else count as removed, then added. */
export function pairedSequence(oldKeys, newKeys, alike);

const order = pairedSequence(oldCells.map(cellKey), newCells.map(cellKey), (a, b) => alike(oldCells[a], newCells[b]));
```

- Keys compare with `===`, as `editScript` compares them.
- Within each stretch between kept items, the order is pairs, then removed, then added.
- `notebook-diff.js`'s pairing by order calls it. Its pairing by id, and every result, are unchanged, so `notebook-diff.test.js` and its benchmark pass as they are.

### `pptx.js`

```js
/** @typedef {{ position: number, id: string, hidden: boolean, content: Leaf[], notes: Leaf[] }} Slide */
/** @typedef {{ slides: Slide[], pkg: Package }} Deck */
/** Reads a `.pptx` file's bytes; rejects with an OfficeError: notDeck, tooMuchText, or the zip's or XML's reason with its part and line. */
export async function readPptx(bytes);
```

The reading rules are the summary's **Reading slides**. In addition:

- **Not a deck.** A file that isn't a zip, or whose presentation part is missing, rejects with `notDeck`.
- **Positions.** `position` counts from 1 in `p:sldIdLst` order.
- **Numbering.** A slide's content and its notes are each numbered from 1 for `lines` and `paragraph`, as `docx.js` numbers a document's leaves.
- **Headings.** The title placeholder's text is a heading of level 2, so a slide's title reads under the card's label.
- **Placeholders,** by kind:

  | Graphic | Placeholder |
  |---|---|
  | A graphic frame whose `a:graphicData` `uri` ends in `/chart` | `chart` |
  | A graphic frame whose `a:graphicData` `uri` ends in `/diagram` | `diagram` |
  | A graphic frame with `p:oleObj`, or any other non-table graphic | `object` |
  | A `p:pic` whose `p:nvPr` holds `a:videoFile` | `video` |
  | A `p:pic` whose `p:nvPr` holds `a:audioFile` | `sound` |

  Each sits in its own paragraph, in the shape's place.
- **Pictures** are image runs with `image.crc`, as the Word reader makes them. Their parts load through `ooxml.js`'s `pictureUrl`.
- **Text limit.** Every slide's content and notes together hold at most 1,048,576 UTF-16 code units. Past it, the reader rejects with `tooMuchText`.

### `slides-diff.js`

```js
/** @typedef {ReturnType<typeof leafDiff>} ProseModel */
/** @typedef {{ kind: 'unchanged'|'changed', old: Slide, new: Slide, content: ProseModel, notes: ProseModel, rows: number[] }
             | { kind: 'removed'|'added', slide: Slide, content: ProseModel, notes: ProseModel, rows: number[] }
             | { kind: 'fold', items: SlideItem[] }} SlideItem */
/** @typedef {{ slidesChanged: number, slidesAdded: number, slidesRemoved: number }} SlideCounts */
```

```js
/** Two decks' slides merged, null for a side the file lacks: `{ status, sameContent, items, counts }`. */
export function slidesDiff(old, updated);
/** Folds slides as `foldItems` folds prose, and all of them when none changed, keeping open each slide that shows one of the rows in `keep`. */
export function foldSlides(items, keep = []);
/** The counts line in the window's words, such as "2 slides changed, 1 added, 1 removed"; '' when nothing changed. */
export function countsText(counts, words);
```

The rules are the summary's **The slides diff**. In addition:

- **Status.** `status` is `added` for a null old side, `removed` for a null new side, else `changed`. `sameContent` is true when the status is `changed` and every slide is unchanged.
- **Keys.** A slide's key joins its hidden state with `leafKey` of each content and notes leaf. Positions and ids stay out of it.
- **Text.** A slide's text, for pairing, is its content's and notes' plain text. Texts over 20,000 characters don't pair, as notebook cells' don't.
- **Models.** Every item but a fold carries its content and notes as `leafDiff` gives them:
  - an unchanged slide: each side against itself;
  - a changed pair: old against new;
  - a removed slide: against null;
  - an added slide: null against it.
- **Rows.** Each item's `rows` is `[n]`, its index in the merged order, so folds open by it.

### `pdf-diff.js`

```js
/** @typedef {{ width: number, height: number, text: string, fingerprint: string }} PdfPage */
/** @typedef {{ state: 'pages', pages: PdfPage[] } | { state: 'absent'|'notRegular'|'unreadable'|'locked' }
             | { state: 'tooLarge', size: number } | { state: 'tooManyPages', count: number }} PdfRead */
/** @typedef {{ op: 'equal'|'delete'|'insert', text: string }} TextSegment */
```

```js
/** @typedef {{ kind: 'unchanged', old: number, new: number, page: PdfPage, rows: number[] }
             | { kind: 'changed', old: number, new: number, oldPage: PdfPage, newPage: PdfPage, segments: TextSegment[]|null, rows: number[] }
             | { kind: 'removed'|'added', index: number, page: PdfPage, rows: number[] } | { kind: 'fold', items: PageItem[] }} PageItem */
/** @typedef {{ pagesChanged: number, pagesAdded: number, pagesRemoved: number }} PageCounts */
```

```js
/** Reads a `pdf` reply into its state; throws an Error naming what was expected for a malformed one. */
export function readPdf(reply);
/** Two PDFs' pages merged, null for a side the file lacks: `{ status, dataOnly, items, counts }`. */
export function pdfDiff(oldPages, newPages);
/** Folds every run of unchanged pages, however short, keeping open each page that shows one of the rows in `keep`; an added or removed file's don't fold. */
export function foldPages(items, keep = []);
/** The counts line, such as "2 pages changed, 1 added"; '' when nothing changed. */
export function countsText(counts, words);
/** A page's drawing width in pixels: its shown width in CSS pixels times the screen's scale, rounded up to a multiple of 200, from 200 to 2400. */
export function drawingWidth(shownWidth, scale);
```

The rules are the summary's **The PDF diff**. In addition:

- **`readPdf`** checks each state's fields. A page needs a positive finite width and height, a string text, and a fingerprint of 64 lowercase hex digits. It ignores `working`.
- **Indexes.** Pages are indexed from 0; the view numbers them from 1.
- **Status** is as for slides. **`dataOnly`** is true when the status is `changed` and every page is unchanged.
- **Rows.** Each item's `rows` is `[n]`, its index in the merged order.
- **Segments.**
  - A changed pair's `segments` come from `editSegments` of the two texts, whitespace runs as one space.
  - They're null when the texts are equal after that, or either is over 20,000 characters.

### Words

In both vocabularies:

| Group | Keys |
|---|---|
| `slides` | `changed`, `added`, `removed`, each with one and other forms naming slides; `alsoAdded`, `alsoRemoved`: "{count} added", "{count} removed" |
| `pages` | the same, naming pages |

The first count in a line names its noun, and later ones use the `also` forms, as the settings counts do.

## Verification

`node --test web/test/paired-sequence.test.js web/test/notebook-diff.test.js web/test/notebook-diff-bench.test.js web/test/pptx.test.js web/test/slides-diff.test.js web/test/slides-diff-bench.test.js web/test/pdf-diff.test.js`:

- **`paired-sequence`:**
  - equal sequences;
  - an insertion, a deletion and a move;
  - pairs in order while `alike`, then the rest;
  - the order within a stretch;
  - empty sides.
- **`notebook-diff`** and its benchmark: unchanged and passing.
- **`pptx`, on small decks built with `zipArchive`,** one test per reading rule:
  - parts from `_rels/.rels`, and the fallback;
  - slide order from `p:sldIdLst`, not part names;
  - groups and Alternate Content;
  - the title first, as a heading;
  - runs, breaks, fields;
  - formatting with `u="none"` and `strike="noStrike"`;
  - links;
  - list items:
    - by `a:buChar` and `a:buAutoNum`;
    - by body, object and untyped placeholders, and `a:buNone`;
    - levels 0 to 8;
  - tables with and without `firstRow`;
  - pictures with `crc`;
  - each placeholder kind;
  - textless shapes skipped;
  - speaker notes from the notes slide's body;
  - `show="0"`;
  - `position`, `id`, and each list's numbering;
  - `notDeck` for a file that isn't a zip and for a zip without the presentation part;
  - `tooMuchText` just past the limit.
- **`pptx`, on the `office` set's recorded `sales/pitch.pptx`:** Start the office files' 16 slides with their titles, bullets and levels, table, numbered text box, pictures, chart, diagram and video placeholders, link and notes.
- **`slides-diff`, on small decks:**
  - pairing:
    - by key;
    - by similarity;
    - both textless;
    - the 20,000-character cap;
  - a hidden state change as a changed pair;
  - `sameContent` for decks whose slides are equal, and `foldSlides` folding all of them;
  - a moved slide as removed and added;
  - each item's models;
  - the order rule;
  - folds: start, middle, end, exactly four, a kept row;
  - an added and a deleted deck;
  - counts and `countsText` in both vocabularies.
- **`slides-diff`, on the recorded Refresh the pitch:**
  - slide 1's changed title and replaced picture;
  - slide 2's edited and added bullets;
  - slide 3's cell;
  - of slides 12 and 13, the one the edit script doesn't keep removed and added in its new place, the other unchanged;
  - slide 14's notes;
  - slide 15 removed;
  - slide 16 hidden;
  - the new last slide;
  - the fold of slides 6 to 9;
  - counts: 5 changed, 2 added, 2 removed.
- **`slides-diff-bench`:** a generated deck goes through `readPptx` of both sides, `slidesDiff` and `foldSlides` in under 1,000 ms, the fastest of three runs after a warm-up.
  - It has 500 slides, each with a title, five bullets, a table on every tenth, and notes, with ten slides changed.
  - If it can't pass, step 7's text limit is lowered until a deck at the limit passes, and the summary follows.
- **`pdf-diff`, on small replies:**
  - `readPdf`: each state, and a malformed one for each field;
  - pairing:
    - by key;
    - by similarity;
    - both textless;
  - a look-only change with `segments` null;
  - a text change's segments;
  - the 20,000-character cap;
  - `dataOnly`;
  - folds of every unchanged run, one page long included, and a kept row;
  - an added and a deleted file, unfolded;
  - counts and `countsText` in both vocabularies;
  - `drawingWidth` at scales 1 and 2, rounding, and both bounds.
- **`pdf-diff`, on the `office` set's recorded `pdf` replies:**
  - **Update the brochure prices:**
    - the cover changed without segments;
    - the new page 2 added;
    - old page 4, now 5, changed with the price's segments;
    - the unchanged runs folded;
    - counts: 2 changed, 1 added.
  - **Re-export the brochure:** `dataOnly`.
  - **Fix the claim form's address:** page 2 changed.
  - **The untracked flyer:** `added`.

## Left to later steps

Drawing slides: step 7. Drawing pages: step 8.

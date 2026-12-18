# Step 5 — The unit comments model

## Goal

The pure decisions behind comments on the Settings, Notebook, Slides and PDF views, tested under node. Each view shows units: settings, notebook cells, slides or pages. The decisions are:

- what a unit's Comment holds;
- what text selected in units becomes;
- what Undo this and Keep this send for a setting;
- where each comment of such a view is now: at the top, or under a unit.

The settings model gives each list position on both sides, and the notebook model each cell's number on both sides, which the fields need. Steps 6 and 7 draw all this.

## Files affected

| File | Change |
|---|---|
| `web/js/unit-comments.js` | New: units, a unit's fields, a selection's fields, setting drafts, placement |
| `web/js/settings-diff.js` | List segments gain their position on each side |
| `web/js/notebook-diff.js` | Items gain their cell's number on each side |
| `web/js/words.js` | The refusals' texts, in both vocabularies |
| `web/test/unit-comments.test.js` | New: each rule on small documents and on the `data` and `office` sets |
| `web/test/settings-diff.test.js` | Segments' positions on each side |
| `web/test/notebook-diff.test.js` | Items' numbers on each side |

## Change surface

### The models

- **`settings-diff.js`.** A list segment becomes `{ index, identity, old, new }`: `old` and `new` are the item's positions from 0 on each side, null on a side without it. `index` stays `new ?? old`, so labels don't change.
- **`notebook-diff.js`.** Every item but a fold gains `numbers: { old, new }`: its cell's number from 1 among each side's cells, null on a side without it.

### Units

```js
/** @typedef {{ item: number, deleted: boolean, text: string }} UnitRun   item: the unit's index in `unitsOf(view)`; a view puts a space between its blocks */

/** A file view's units in order: a settings view's entries, or a notebook's, a deck's or a PDF's items. */
export function unitsOf(view) // → object[]
```

`view` is the diff view's file view: `{ kind: 'settings', settings }`, `{ kind: 'notebook', notebook }`, `{ kind: 'slides', slides }` or `{ kind: 'pdf', pdf }`.

### A unit's fields

```js
/** A unit's comment fields on a side, by default its own: its place, side, and lines and diffLines on a text file. */
export function unitFields(view, file, at, side = null) // → { fields }

const { fields } = unitFields(shown.view, shown.file, at);
```

This is a decision, as the summary's "A unit's side and number" states:

1. **Its own side** is `old` for a removed unit, else `new`.
2. **Its place on the side:**

   | Unit | Fields |
   |---|---|
   | Setting | `setting`: its path, each list segment by its position on the side |
   | Notebook cell | `cell`: its number on the side; `cellId`: that side's cell's `id`, when it has one |
   | Slide | `slide`: the side's slide's `position` |
   | Page | `pdfPage`: its index on the side plus 1 |

3. **`side`** comes with the place.
4. **Lines.** A setting's and a notebook cell's fields add `lineFields(file, unit.rows, side)`, when it isn't null.
5. **A setting with an empty path**, the document's root, gives only its lines, as a line comment. Over 400 lines, it's a file comment.

### A selection's fields

```js
/** A text selection's comment fields in a settings, notebook, slides or PDF view; or the notice refusing it. */
export function unitSelectionFields(view, file, runs, words) // → { fields } | { refused }
```

1. **The side** is `old` when every run is deleted text, else `new`. The side's runs are kept: `new` leaves out deleted runs, and `old` keeps only them.
2. **Settings:**
   - the kept runs' entries give their longest common path on the side, compared segment by segment: the same key, or the same position on the side;
   - the fields are that path as `setting`, the side, and `lineFields` of all those entries' rows;
   - one entry's path is its own;
   - no common segment refuses: `words.review.selectSettings`, "Select one setting, or settings in one group, to comment on them."
   - No quote.
3. **Notebook cells, slides and pages:**
   - the kept runs must be in one unit, else it refuses: `words.review.selectInCell`, `selectInSlide` or `selectInPage`, such as "Select text within one slide to comment on it.";
   - the quote is `quoteText` of the kept runs' texts joined; an empty quote refuses with `words.review.selectText`;
   - the fields are `unitFields` of that unit on the side, with the quote.

### Settings' changes

```js
/** Whether a setting offers Undo this and Keep this: every entry of a settings file whose status is `changed`, unless only its formatting changed. */
export function settingChanges(view, at) // → boolean
/** A setting's Undo this or Keep this draft: its fields on its own side, and the text. */
export function settingDraft(view, file, at, action, words) // → { fields, text }
```

### Placement

```js
/** A unit view's comments, the editor's among them: those at the top, and those under each unit by index. */
export function placeUnitComments(view, file, comments, rows) // → { top: [{ comment, located }], under: Map(at → [{ comment, located }]) }
```

This is a decision, as the summary's "Finding a comment on its own place" states:

1. **File comments,** and comments outdated by their lines, go to the top, as `placeComments` puts them.
2. **Line comments without a place,** in a settings file or a notebook, go under the unit holding their located last row, as today: `entryOfRow` for settings, `itemOfRow` for notebook items.
3. **A comment with a place and `diffLines`** goes under the unit holding its located last row, when its lines are in place or moved.
4. **A comment with a place and no `diffLines`** is found on its side:
   - `setting`: the entry whose path on that side equals it;
   - `cell`: the unit whose cell on that side has `cellId`, when the comment has one, else whose number on that side is `cell`;
   - `slide`: the unit whose slide on that side has that position;
   - `pdfPage`: the unit whose page index on that side is `pdfPage` − 1.
5. **A quote** must be in the found unit's text on the comment's side, matched as prose matches: exact after normalizing whitespace, a cut quote by its text before the "…". A unit's text on a side is:
   - a notebook cell: its source, then each output's text: a stream's, a Markdown, text or JSON output's, and an error's name, value and traceback;
   - a slide: `sideText` of its content's items, then of its notes';
   - a page: its text.
6. **Not found,** or its quote gone, goes to the top as `changedSince`.
7. **Order** in each place keeps the order of `comments`.

## Verification

`node --test`:

- `unit-comments.test.js`, on small documents built with each model:
  - units of each view kind;
  - a unit's fields on each side for each kind: a removed setting's old positions, a moved list item's new position, a cell with and without an id, a moved slide's positions, a page added and removed;
  - an empty path giving lines only, and a file comment over 400 lines;
  - selections: one setting; two settings in a group giving the group; two top-level settings refused; deleted text only giving `old` and that side's number; text across two cells, slides or pages refused; an empty quote refused;
  - settings' changes: every entry of a changed file, none in an added file or a formatting-only change; each draft's fields and text;
  - placement: each rule above, a quote gone from its slide going to the top, a cell found by id after its number changed.
- `unit-comments.test.js`, on recorded sets:
  - `data`: "Raise cat prices and add Premium" in `site/prices.json`, the `cats` setting's fields and the added `premium` plan's position; "Rerun the claims analysis" in `analysis/claims.ipynb`, a cell's number, id and lines;
  - `office`: "Refresh the pitch" in `sales/pitch.pptx`, a changed slide's number and a quote found in it; "Update the brochure prices" in `marketing/brochure.pdf`, a changed page's number and a quote from its text.
- `settings-diff.test.js` and `notebook-diff.test.js`: the new positions and numbers. Their other expectations are unchanged.

## Left for later

- The views' Comment, selection, cards, outlines and Undo/Keep: steps 6 and 7.

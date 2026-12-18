# Step 6 — Comments on settings and notebooks

## Goal

In the Settings view, the user comments on a setting, or on settings selected as text, and clicks Undo this or Keep this on a change. In the Notebook view, they comment on a cell, or on text selected in one. Cards sit under their setting or cell, and the current comment's unit is outlined. Each comment takes a screenshot while Screenshots is on. A launch checks the whole path, from the grid and the settings to `heres review`.

## Files affected

| File | Change |
|---|---|
| `web/js/selected-text.js` | New: the selection's text by unit, with deleted text marked, and its rectangle |
| `web/js/settings-file-view.js` | Entries as units: Comment, Undo this and Keep this on pointing, the outline, selected runs |
| `web/js/notebook-view.js` | Cells as units: Comment on a cell's label, the outline, selected runs |
| `web/js/diff-view.js` | Places settings' and notebooks' comments with `placeUnitComments`; their marks, units' Comment and settings' changes |
| `web/js/main.js` | Comments, a unit's Comment and drafts for settings and notebooks |
| `web/css/app.css` | The units' controls and outline |

## Change surface

### Selected text by unit (`selected-text.js`)

```js
/** The selection's text in `root`'s units (`[data-unit]`), in document order, deleted text marked, and its rectangle in the page's viewport; null for none. */
export function selectedUnitRuns(root) // → { runs: UnitRun[], rect: { x, y, width, height } } | null

const selected = selectedUnitRuns(settingsRoot);
```

- **A run** is the selected characters of one unit and one kind of text, in document order. `item` is the unit's `data-unit` index.
- **Deleted text:**
  - in a `del`, or a `.prose-delete`;
  - in a deleted line's row (`.diff-del`);
  - in a unit marked removed (`data-unit-removed`).
- **Left out:** text in cards, editors, controls, labels, folds and images.
- **Blocks.** A space separates the text of two blocks or rows within a unit.
- **The rectangle** is the union of the selection's client rectangles.

### The settings view (`settings-file-view.js`)

`show` gains inputs, and the view gains callbacks:

| Input | Meaning |
|---|---|
| `cards` | As now, by entry index: notes, then comment cards and the editor |
| `current` | The index of the entry to outline, the current comment's, or null |
| `changes` | Whether entries offer Undo this and Keep this |
| `commenting` | Whether entries offer Comment |

| Callback | Called with |
|---|---|
| `onCommentUnit({ at, rect })` | An entry's Comment |
| `onChangeAction({ at, action, rect })` | An entry's Undo this or Keep this |

It returns `selectedRuns()`, which is `selectedUnitRuns` of its root.

**States:**

- **Units.** Each entry is a unit: `data-unit` is its index, and `data-unit-removed` marks a removed one.
- **Controls.** Pointing at an entry shows, at its end:
  - Comment, while `commenting`;
  - Undo this and Keep this, while `changes` and `settingChanges` allow.

  They take no focus. Each gives the entry's rectangle.
- **The outline.** The `current` entry is outlined. An entry past the first 500 that holds a card or is current shows, as entries with cards do now.

### The notebook view (`notebook-view.js`)

The same inputs and callbacks as the settings view, by item index, without `changes`. It returns `selectedRuns()`.

**States:**

- **Units.** Each cell is a unit: `data-unit` is its item's index, and `data-unit-removed` marks a removed cell. Its source, Markdown included, and its outputs are its text.
- **Controls.** Pointing at a cell's label shows Comment at its end, while `commenting`. It gives the cell's rectangle and takes no focus.
- **The outline.** The `current` cell is outlined. A cell holding a card or the editor stays out of folds, as now.

### The diff view

- **Placement.** Settings and notebooks place comments with `placeUnitComments(view, file, comments, rows)`:
  - `top` joins the top cards;
  - `under` joins each unit's cards after its notes;
  - notes keep today's placement.
- **The outline** is the unit of the current comment's entry in `under`. Making another comment current moves it without drawing again.
- **`selectedMark()`** gives `{ kind: 'runs', runs, rect }` for a settings or notebook view, from its `selectedRuns()`.
- **`onCommentUnit`** gives `{ at, rect }`, and `onChangeAction` a settings entry's `{ at, action, rect }`.
- **`changes`** is on while comments can be added and no editor holds text.
- **`revealComment(key)`** scrolls to its unit, then its card.

### The page (`main.js`)

- **`addComment`.** Runs in a settings or notebook view go through `unitSelectionFields`.
- **A unit's Comment** takes `unitFields(view, file, at)`.
- **Undo this and Keep this** in a settings view take `settingDraft`.
- **Screenshots** and the rest follow step 4's paths.

## Verification

- `node --test`: existing suites.
- **Mock-mode review of `?mock=data&mode=product`,** window at least 1,100 px wide:
  - "Raise cat prices and add Premium", `site/prices.json`:
    - an entry's Comment opens the editor under it, outlined, labelled `prices › cats` or as its path reads;
    - after Send Review, `globalThis.heres.lastReviewSent` shows `setting`, `side`, `lines` and `diffLines`;
    - text selected across two plans' settings comments on their group, and across two top-level settings refuses with the notice;
    - Undo this on the brand colour adds a draft at once; on the added plan, its draft is on `new`.
  - "Retitle the site and tidy settings", `config/site.yaml`: a setting in a list, labelled with its item.
  - "Rerun the claims analysis", `analysis/claims.ipynb`:
    - a cell's Comment opens the editor under it, labelled "Cell" with its number; `cellId` is sent;
    - text selected in a code cell's output gives the quote;
    - text across two cells refuses with the notice.
  - Screenshots are listed in `globalThis.heres.screenshots.taken` for each.
- **Mock-mode review of `?mock=data&on=settingsView,notebookView`** in Engineering mode: the same in git words, list items as `[1]`.
- **Mock-mode review of `?mock=data&mode=product&notes`:** notes stay under their settings and cells, before comments.
- `scripts/build.sh debug`.
- **Launch, asked first:** the debug build, on a scratch repository in the scratchpad: a CSV and a JSON file committed, then a commit changing two cells and two settings. In Product mode:
  - comment on a range of cells and on a setting, then Send Review;
  - `build/Heres.app/Contents/Helpers/heres review`, run in the repository, prints the range, values, setting, lines and screenshots;
  - each screenshot's PNG is cropped around its cells or setting.

## Left for later

- Slides and PDF pages: step 7, which uses `selected-text.js`.

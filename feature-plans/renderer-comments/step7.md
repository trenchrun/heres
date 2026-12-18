# Step 7 — Comments on slides and PDF pages

## Goal

In the Slides view, the user comments on a slide, or on text selected on one or in its speaker notes. In the PDF view, they comment on a page, or on text selected in a changed page's text. Cards sit at the end of their slide or under their page, and the current comment's slide or page is outlined. Each comment takes a screenshot of the slide or page while Screenshots is on. The README and the roadmap describe comments on every file view.

## Files affected

| File | Change |
|---|---|
| `web/js/slides-view.js` | Slides as units: Comment on a slide's label, cards at a slide's end, the outline, selected runs |
| `web/js/pdf-view.js` | Pages as units: Comment on a page's label, cards under a page, the outline, selected runs |
| `web/js/diff-view.js` | Places slides' and PDFs' comments with `placeUnitComments`; their marks and units' Comment |
| `web/js/main.js` | Comments and a unit's Comment for slides and PDFs |
| `web/css/app.css` | The labels' control, the cards in a slide and under a page, the outline |
| `README.md` | Comments on cells, settings, notebook cells, Word text, slides and PDF pages |
| `docs/modes-roadmap.md` | The comments table gains slides and notebook cells' ids; which views offer Undo this and Keep this; cards in file views |

## Change surface

### The slides view (`slides-view.js`)

`show` gains inputs, and the view gains a callback:

| Input | Meaning |
|---|---|
| `cards` | `Map(at → nodes)`: comment cards and the editor at the end of a slide's card, by its index in the model's items |
| `current` | The index of the slide to outline, or null |
| `commenting` | Whether slides offer Comment |

| Callback | Called with |
|---|---|
| `onCommentUnit({ at, rect })` | A slide's Comment |

It returns `selectedRuns()`, which is `selectedUnitRuns` of its root.

**States:**

- **Units.** Each slide's card is a unit: `data-unit` is its index, and `data-unit-removed` marks a removed slide. Its content and speaker notes are its text. Its label isn't.
- **Controls.** Pointing at a slide's label shows Comment at its end, while `commenting`. It gives the slide card's rectangle and takes no focus.
- **Cards** sit at the end of their slide's card, after its speaker notes.
- **Folds.** A slide holding a card or the editor stays out of folds.
- **The outline.** The `current` slide's card is outlined.
- **Added and deleted decks** show their slides unmarked, as now, with the same controls.

### The PDF view (`pdf-view.js`)

The same inputs and callback as the slides view, by page item index. It returns `selectedRuns()`.

**States:**

- **Units.** Each page is a unit: `data-unit` is its index, and `data-unit-removed` marks a removed page. Its text under a changed page is its only text. Its drawings aren't text.
- **Controls.** Pointing at a page's label shows Comment at its end. It gives the page's rectangle, its drawings and text included, in either image layout.
- **Cards** sit under their page, after its text.
- **Folds.** A page holding a card or the editor stays out of folds.
- **The outline.** The `current` page is outlined.

### The diff view

- **Placement.** Slides and PDFs place comments with `placeUnitComments(view, file, comments, rows)`:
  - `top` joins the top cards;
  - `under` goes to the view's `cards`;
  - notes stay at the top.
- **The outline** follows the current comment, as in step 6.
- **`selectedMark()`** gives `{ kind: 'runs', runs, rect }` for a slides or PDF view.
- **`onCommentUnit`** gives `{ at, rect }`.
- **`revealComment(key)`** scrolls to its slide or page, then its card.

### The page (`main.js`)

- **`addComment`.** Runs in a slides or PDF view go through `unitSelectionFields`.
- **A unit's Comment** takes `unitFields(view, file, at)`.
- **Screenshots** of a slide or page take its rectangle, which the app clamps to the visible area, as for any comment.

### Docs

- **README**, Notes and reviews: in file views you comment on cells, a setting, a notebook cell, Word text, a slide or a PDF page, or on text selected in them. You can undo or keep a change in Word documents, settings and tables in one click. Comments on rendered text, Word documents and pages follow to the agent's later versions.
- **`docs/modes-roadmap.md`**, Comments on rendered views:
  - the table gains "Slides | text, or a slide | the quote and the slide's number", and the Notebook row sends "the cell's number and id";
  - "Undo this" and "Keep this" are offered in rendered Markdown, Word documents, settings files and tables;
  - in file views, cards sit under what they're on, and only Word documents' quotes follow to newer versions.

## Verification

- `node --test`: existing suites.
- **Mock-mode review of `?mock=office&mode=product`,** window at least 1,100 px wide:
  - "Refresh the pitch", `sales/pitch.pptx`:
    - a slide's Comment opens the editor at the end of its card, outlined, labelled "Slide" with its number;
    - text selected on a slide, and in its speaker notes, gives the quote;
    - deleted words only give `old` and the slide's old number;
    - text across two slides refuses with the notice;
    - after Send Review, `globalThis.heres.lastReviewSent` shows `slide`, `side` and the quotes, and no `lines`.
  - "Update the brochure prices", `marketing/brochure.pdf`:
    - a page's Comment opens the editor under the page, labelled "Page" with its number, in side by side and in blended layouts;
    - text selected in a changed page's text gives the quote;
    - `pdfPage` and `side` are sent.
  - Screenshots are listed in `globalThis.heres.screenshots.taken` for each.
  - Copy as message names the slide and the PDF page.
- **Mock-mode review of `?mock=office&on=slidesView,pdfView`** in Engineering mode: the same in git words.
- **Mock-mode review of `?mock=office&mode=product&notes`:** notes stay at the top.
- **Mock-mode review of `?mock=data&mode=product`** and of `?mock=book&mode=product`: steps 2 to 6's comments unchanged.
- `scripts/build.sh debug`.
- **Launch, asked first:** the debug build, on a scratch repository in the scratchpad. It holds a Word document written with `textutil -convert docx` and a PDF printed with `cupsfilter`, committed, then a commit changing a paragraph of each. In Product mode:
  - comment on text in the Word document and on a PDF page, then Send Review;
  - `build/Heres.app/Contents/Helpers/heres review` prints `paragraph`, `pdfPage` and their screenshots;
  - the PDF page's screenshot shows the drawn page.

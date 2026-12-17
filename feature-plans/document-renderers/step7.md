# Step 7: Slides view

## Goal

PowerPoint decks show as their slides, in the diff pane and in the one scroll's sections, with the header's chooser offering Slides. Each slide is a card with its title, text, tables, pictures, placeholders and speaker notes. A changed slide shows its changes inline, and removed and added slides are marked whole. Unchanged stretches fold. A side the page can't show falls back to the file's sizes with a line saying why. Product mode turns the view on by default.

## Files affected

| File | Change |
|---|---|
| `web/js/slides-view.js` | New: draws the counts, slide cards, notes and folds |
| `web/js/diff-view.js` | Hosts the `slides` body |
| `web/js/main.js` | Loads a deck's sides into the `slides` view, with its fallbacks and picture loader; the one scroll's estimate kind |
| `web/js/file-kinds.js` | `slides` → `slidesView`, its chooser; a binary-only kind |
| `web/test/file-kinds.test.js` | Its switch, chooser and `offersView` |
| `web/js/words.js` | The chooser, the slide texts and the unreadable lines, in both vocabularies |
| `web/css/app.css` | Slide cards, labels, the Hidden mark, notes, marks and folds |
| `Sources/GitCore/Modes.swift` | Product's defaults gain `slidesView` |
| `Tests/GitCoreTests/ModesTests.swift` | Product's defaults |
| `web/test/fixtures/modes.json`, `settings.json` | Regenerated |
| `docs/settings.md` | Slides view, on in Product mode |

## Change surface

### `file-kinds.js`

| Kind | Switch | Chooser: off / on | Title |
|---|---|---|---|
| `slides` | `slidesView` | `info` / `slides` | `slidesTitle`: "PowerPoint decks show this way in {mode} mode." |

`slides` joins the kinds offered only when git reads the file as binary.

### The loaded view

`viewedDiff` gains `slides`, which reads the sides as the `word` view does, with `readPptx` and `slidesDiff`:

```js
/** @typedef {{ kind: 'slides', slides: ReturnType<typeof slidesDiff>, loadImage: Function }} SlidesView */
```

- **Fallbacks** are the Word view's. An unreadable side gives `unreadableOffice` with kind `slides`.
- **`loadImage({ src, side })`** gives `pictureUrl` of that side's deck's package, kept by side and part while the same file shows.
- **The one scroll.** `sectionView` returns `document` for `slides`.

### `slides-view.js`

```js
/** Creates the Slides view in `root`; `onToggleFold(rows)` reports a fold opened or closed by the rows it holds. */
export function createSlidesView(root, { onToggleFold = () => {} } = {});

view.show({ slides, words, top, openRows, loadImage });
view.dispose();
```

**States:**

| State | Shows |
|---|---|
| `changed` | The counts line, then the items, folded by `foldSlides` with `openRows` |
| `sameContent` | `slides.sameContent`, then the slides, which `foldSlides` folds into one |
| `added` or `removed` | Every slide, unmarked |
| No slides | `slides.noSlides` |

**Each card:**

- **The label:**
  - "Slide {number}";
  - "Slide {number}, was {old}" for a pair whose position changed;
  - a removed slide's old position.
- **Hidden.**
  - A hidden slide's label is followed by "Hidden".
  - A pair whose hidden state changed shows that mark inserted, or struck through when the slide is no longer hidden.
- **Content:** `proseBlocks` of its `content`, with every row open, so a slide never folds within itself. Its pictures load through `loadImage`, on the side each block shows.
- **Speaker notes:** under "Speaker notes", `proseBlocks` of its `notes`, when either side has notes.
- **Marks.** A removed slide's card is marked removed as a whole, and an added one marked added.

**Folds:** "{count} unchanged slides", opening in place through `onToggleFold`.

### `diff-view.js`

- **The body.** A `slides` view draws its top lines, then `createSlidesView`'s view, in its own scroller, which joins `SCROLLERS`.
- **The top lines:** the fallback line, then notes and comments, all at the top.
- **What doesn't show.**
  - Text selected in the view makes no quote.
  - Undo this and Keep this don't show.
  - The layout toggle is hidden.

  Comment in the header comments on the file.

### Catalog

`ToolCatalog`'s Product defaults turn `slidesView` on, and Engineering's stays off.

### Words

In both vocabularies:

- **The chooser:** `views.slides` ("Slides") and `views.slidesTitle`.
- **The `slides` group gains:**
  - `label`: "Slide {number}";
  - `moved`: "Slide {number}, was {old}";
  - `hidden`: "Hidden";
  - `notes`: "Speaker notes";
  - `fold`: one and other forms of "{count} unchanged slides";
  - `noSlides`: "No slides";
  - `sameContent`: "The slides' text, tables and pictures are the same: only the deck's design or data changed.";
  - `unreadable`: "A version of this deck can't be read: {reason}.";
  - `unreadableAt`: "A version of this deck can't be read: {reason}, in {part} line {line}."

### Docs

`docs/settings.md`, Slides view:

- **What shows:** a PowerPoint deck (`.pptx`, `.pptm`) shows its slides in the new deck's order, read by the window from the file. Each slide shows its number, Hidden for a hidden slide, its title, its text with bullets as lists, its tables and pictures, placeholders for charts, diagrams, videos, sounds and embedded objects, and its speaker notes.
- **What doesn't show:** slides aren't drawn as they look, and layouts' and masters' text doesn't show.
- **Changes:** a changed slide shows its changes inline as Rendered Markdown does. Removed and added slides are marked whole, and a moved slide shows as removed and added.
- **The counts line** at the top counts changed, added and removed slides.
- **Folds:** unchanged slides more than two from a change fold.
- **Notes and comments** are on the whole file.
- **Fallbacks:** a version over 10 MiB, with over 1 MiB of text, or that can't be read shows the sizes with a line saying why.
- **Defaults:** on in Product mode.

## Verification

- **`node --test web/test/file-kinds.test.js`:**
  - the kind's switch, chooser and labels in both vocabularies;
  - `offersView` for a binary deck, and false for one git reads as text and for an LFS pointer.

  Then every web test.
- **`swift test --filter ModesTests`:** Product's defaults include `slidesView`; Engineering's don't.
- **`swift run make-fixtures`:** `modes.json` and `settings.json` change only by the default.
- **`scripts/build.sh debug`.**
- **Mock-mode review:**
  - **`?mock=office&mode=product`,** Refresh the pitch:
    - the counts line;
    - slide 1's title struck through and marked, and its logo before and after;
    - slide 2's edited and added bullets, nested;
    - slide 3's table cell;
    - the fold of slides 6 to 9, opening on a click, with the chart, diagram and video placeholders inside;
    - the moved slide's removed and added cards, with "Slide n, was m" on the slides after it;
    - slide 14's notes under Speaker notes;
    - slide 15 removed;
    - slide 16's Hidden mark inserted;
    - the new last slide added.
  - **Start the office files:** the added deck's 16 slides, unmarked, with the numbered text box, the link's address on hover and the notes.
  - **The one scroll:** the deck's section among the Word document's and the PDFs'.
  - **`?mock=office&mode=product&notes`:** the pitch's note at the top of its deck.
  - **`?mock=office&on=slidesView`,** in Engineering mode: the chooser, choosing Info and back.
  - **`?mock=office&mode=product`'s Word view:** unchanged from step 5.

## Left to later steps

Comments on a slide: roadmap step 5.3, `renderer-comments`.

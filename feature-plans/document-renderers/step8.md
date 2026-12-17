# Step 8: PDF view

## Goal

PDFs show as their pages, in the diff pane and in the one scroll's sections, with the header's chooser offering Pages. Pages pair by the PDF model, every run of unchanged pages folds, and a changed page compares as Image compare does. Its text changes show under it. Each page draws as it nears the visible area, at the width it shows at. A side the page can't show falls back to the file's sizes with a line saying why. Product mode turns the view on by default, and the README and the roadmap record the three views.

## Files affected

| File | Change |
|---|---|
| `web/js/pdf-view.js` | New: draws the counts, pages, comparisons, text changes and folds, and asks for drawings as pages near the view |
| `web/js/image-view.js` | `compareNode` shows a side's caption when it has one |
| `web/js/diff-view.js` | Hosts the `pdf` body; the image layout reaches it |
| `web/js/main.js` | Loads the sides' `pdf` replies into the `pdf` view, with its fallbacks and page loader; the one scroll's estimate kind |
| `web/js/file-kinds.js` | `pdf` → `pdfView`, its chooser; a binary-only kind |
| `web/test/file-kinds.test.js` | Its switch, chooser and `offersView` |
| `web/js/words.js` | The chooser, the page texts and the fallback lines, in both vocabularies |
| `web/css/app.css` | Pages, labels, placeholders, text changes and folds |
| `Sources/GitCore/Modes.swift` | Product's defaults gain `pdfView`, so they hold every File views tool again |
| `Tests/GitCoreTests/ModesTests.swift` | Product's defaults |
| `web/test/fixtures/modes.json`, `settings.json` | Regenerated |
| `docs/settings.md` | PDF view, on in Product mode |
| `README.md` | Product mode's file views gain Word documents, decks and PDFs |
| `docs/modes-roadmap.md` | The PDF row: pages drawn by the app with PDFKit |

## Change surface

### `file-kinds.js`

| Kind | Switch | Chooser: off / on | Title |
|---|---|---|---|
| `pdf` | `pdfView` | `info` / `pages` | `pdfTitle`: "PDFs show this way in {mode} mode." |

`pdf` joins the kinds offered only when git reads the file as binary. A PDF git reads as text shows its line diff without a chooser.

### The loaded view

`viewedDiff` gains `pdf`:

```js
/** @typedef {{ kind: 'pdf', pdf: ReturnType<typeof pdfDiff>, loadPage: Function }} PdfView */
/** Draws page `index` from 0 of a side at `width` pixels: `{ url, width, height }`, or `{ reason, error? }`. */
loadPage({ side, index, width });
```

- **State.** A file git doesn't read as binary shows its line diff.
- **Sides.** It requests `pdf` for each side by `imageSides`, and reads each with `readPdf`. An absent side is null.
- **Fallbacks.** Each shows the file's sizes, with its line at the top:

  | Side's state | View |
  |---|---|
  | `tooLarge` or `notRegular` | `{ kind: 'lines', reason }` |
  | `unreadable`, `locked` | `{ kind: 'lines', pdfReason: state }` |
  | `tooManyPages` | `{ kind: 'lines', pdfReason: 'tooManyPages' }` |

- **The model.** `pdfDiff` of the two sides' pages makes the view.
- **`loadPage`** requests `pdfPage` with the side's `hash` and `path`, `page` as `index + 1`, and `width`. A `drawn` reply gives a `data:` URL of its PNG. Any other state, or a failed request, gives that state or `failed` with its message. Results are kept by side, page and width while the same file shows.
- **Reload key.** The working side's `working` output joins the section's reload key.
- **The one scroll.** `sectionView` returns `document` for `pdf`.

### `pdf-view.js`

```js
/** Creates the PDF view in `root`; `onToggleFold(rows)` reports a fold opened or closed, and `onLayoutChange(layout)` a comparison's layout chosen. */
export function createPdfView(root, { onToggleFold = () => {}, onLayoutChange = () => {} } = {});

view.show({ pdf, words, top, openRows, imageLayout, loadPage });
view.setImageLayout(layout);
view.dispose();
```

**States:**

| State | Shows |
|---|---|
| `changed` | The counts line, then the items, folded by `foldPages` with `openRows` |
| `dataOnly` | `pages.dataOnly`, then the pages, which `foldPages` folds into one |
| `added` or `removed` | Every page, unmarked, without folds |

**Each page:**

- **The label:**
  - "Page {number}";
  - "Page {old} → {new}" for a pair whose number changed;
  - a removed page's old number.
- **Unchanged:** the new side's drawing alone.
- **Changed:** `compareNode` of both drawings, in the window's image layout. Its control changes the layout for every comparison in the window, as Image compare's does.
- **Removed and added:** `compareNode` of the one drawing, labeled Removed or Added.
- **Captions.** Each side's caption is the page's size in points, such as "612 × 792 pt", in place of its pixels and bytes.
- **Text changes.**
  - A changed page with `segments` shows them under its comparison, deleted text struck through and inserted text marked.
  - An equal stretch over 300 characters shows its first and last 100, joined by "…".
- **A drawing that fails** shows a placeholder of the page's size with the reason, from `images` for `tooLarge` and `notRegular`, else `pages.notDrawn`.

**Drawing:**

- **Placeholders.** Until its drawings arrive, a page shows a placeholder of its size: the shown width, and the height its points give.
- **When.** A page asks for its drawings when its placeholder comes within a screen of the scroller's visible area.
- **Width.** It asks at `drawingWidth(shown width, devicePixelRatio)` for each side, and a changed page draws once both arrive.
- **Resizing.** A shown width that needs a larger drawing width draws the page again. A smaller one keeps the drawing.
- **`dispose`** stops watching, and drawings that arrive after it are dropped.

**Folds:** "{count} unchanged pages", opening in place through `onToggleFold`.

### `image-view.js`

`compareNode` shows a side's `caption`, when it has one, in place of its pixel size and bytes. Image compare and the notebook's comparisons set none, so they show as before.

### `diff-view.js`

- **The body.** A `pdf` view draws its top lines, then `createPdfView`'s view, in its own scroller, which joins `SCROLLERS`.
- **The top lines:**
  - the fallback line: `pdfReason` writes `pages[pdfReason]`, filled with the view's name;
  - then notes and comments, all at the top.
- **Image layout.** `setImageLayout` reaches the PDF view, and its control reports through `onImageLayoutChange`. The global `imageLayout` preference is the one Image compare uses.
- **What doesn't show.**
  - Text selected in the view makes no quote.
  - The layout toggle is hidden.

  Comment in the header comments on the file.

### Catalog

`ToolCatalog`'s Product defaults turn `pdfView` on. Product's `on` set again unions every `.fileViews` id without subtracting any, and Engineering's stays without them.

### Words

In both vocabularies:

- **The chooser:** `views.pages` ("Pages") and `views.pdfTitle`.
- **The `pages` group gains:**
  - `label`: "Page {number}";
  - `moved`: "Page {old} → {new}";
  - `points`: "{width} × {height} pt";
  - `fold`: one and other forms of "{count} unchanged pages";
  - `dataOnly`: "The pages look the same: only the PDF's data changed.";
  - `notDrawn`: "This page couldn't be drawn: {error}";
  - `unreadable`: "A version of this PDF can't be read, so its sizes show.";
  - `locked`: "A version of this PDF is protected by a password, so {view} doesn't show it.";
  - `tooManyPages`: "A version of this PDF has over 500 pages, too many for {view}."

### Docs

- **`docs/settings.md`, PDF view:**
  - **What shows:** a PDF (`.pdf`) that git reads as binary shows as its pages, read and drawn by Heres with macOS's PDFKit.
  - **Pairing and folds:** pages pair across versions, and every run of unchanged pages folds into a button that opens it.
  - **Changes:** a changed page shows Before and After side by side, or blended with a slider, following the image layout, with its text changes under it. Removed and added pages are marked, and a page's label gives its old number when it moved.
  - **The counts line** at the top counts changed, added and removed pages. A PDF whose pages look the same says only its data changed.
  - **Drawing:** pages draw as they near the view.
  - **Notes and comments** are on the whole file.
  - **Fallbacks:** a version over 10 MiB, with over 500 pages, protected by a password, or that can't be read shows the sizes with a line saying why.
  - **Defaults:** on in Product mode.
- **README:** Product mode's What changed lists, in its file views, Word documents as formatted documents with changes inline, PowerPoint decks as each slide's text, tables and pictures, and PDFs as their pages, changed ones side by side or blended.
- **`docs/modes-roadmap.md`:** the PDF row reads "pages paired, changed ones side by side or blended, drawn by the app with PDFKit".

## Verification

- **`node --test web/test/file-kinds.test.js`:**
  - the kind's switch, chooser and labels in both vocabularies;
  - `offersView` for a binary PDF, and false for one git reads as text and for an LFS pointer.

  Then every web test, so Image compare's and the notebook's pass unchanged after the caption.
- **`swift test --filter ModesTests`:** Product's defaults hold every File views tool; Engineering's hold none.
- **`swift run make-fixtures`:** `modes.json` and `settings.json` change only by the default.
- **`scripts/build.sh debug`.**
- **Mock-mode review:**
  - **`?mock=office&mode=product`,** in the side-by-side layout, then in Blend from a page's control:
    - **Update the brochure prices:**
      - the counts line;
      - the cover compared;
      - page 2 added;
      - "Page 4 → 5" with the price's struck and marked text;
      - the two folds, opening on a click;
      - the rotated page drawn landscape;
      - Image compare elsewhere following the layout.
    - **Re-export the brochure:** the data-only line and one fold.
    - **Add the claim form and old files:**
      - the claim form's pages, unmarked;
      - `scans/damaged.pdf`'s sizes with its line.
    - **Fix the claim form's address:** page 2's comparison and text.
    - **The uncommitted changes:** the flyer's page.
    - **The one scroll:** placeholders of the pages' sizes, filled in as the scroll nears them.
  - **`?mock=office&mode=product&notes`:** the brochure's and the claim form's notes at the top of their files.
  - **`?mock=office&on=pdfView`,** in Engineering mode: the chooser, choosing Info and back.
  - **`?mock=data&mode=product`** and **`?mock=book&on=imageCompare`:** comparisons unchanged.
- **A launch, asked first,** of the debug build on a scratch repository in the scratchpad. It holds two commits of a multi-page PDF, one with a page changed, one added, and one PDF with a password:
  - pages draw sharp at the window's width and the screen's scale;
  - a resized window draws wider pages again;
  - the password-protected PDF shows its line.

## Left to later steps

Comments on a PDF's text or page: roadmap step 5.3, `renderer-comments`.

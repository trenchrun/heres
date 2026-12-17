# Step 5: Word view

## Goal

Word documents show in Rendered Markdown's reading layout, in the diff pane and in the one scroll's sections, with the header's chooser offering Document. The page reads both sides' `.docx` files and shows their changes inline. It also shows pictures from the document, placeholders for what it doesn't draw, and a line for tracked changes. A side it can't show falls back to the file's sizes with a line saying why. Product mode turns the view on by default.

## Files affected

| File | Change |
|---|---|
| `web/js/main.js` | Loads a Word document's sides into the `word` view, with its fallbacks and picture loader; the one scroll's estimate kind |
| `web/js/diff-view.js` | Hosts the `word` body: its top lines, then `proseBlocks` |
| `web/js/prose-view.js` | List styles, underline and placeholder runs |
| `web/js/image-compare.js` | `placeholderReason` gains `format` |
| `web/test/image-compare.test.js` | That reason |
| `web/js/file-kinds.js` | `word` → `wordView`, its chooser; the kinds whose views read binary files |
| `web/test/file-kinds.test.js` | Its switch, chooser and `offersView` |
| `web/js/words.js` | The chooser, the Word texts, placeholders and reasons, in both vocabularies |
| `web/js/changes-scroll.js` | `estimatedHeight` for `document` |
| `web/test/changes-scroll.test.js` | That estimate |
| `web/css/app.css` | Underline, placeholders, the tracked-changes line |
| `Sources/GitCore/Modes.swift` | Product's defaults gain `wordView` |
| `Tests/GitCoreTests/ModesTests.swift` | Product's defaults |
| `web/test/fixtures/modes.json`, `settings.json` | Regenerated |
| `docs/settings.md` | Word view, on in Product mode |

## Change surface

### `file-kinds.js`

| Kind | Switch | Chooser: off / on | Title |
|---|---|---|---|
| `word` | `wordView` | `info` / `document` | `wordTitle`: "Word documents show this way in {mode} mode." |

`offersView` offers `spreadsheet`, `word`, `pdf` and `slides` only when git reads the file as binary. One set names those kinds, and `pdf` and `slides` join it with their views.

### The loaded view

`viewedDiff` gains `word`, which reads the sides as `workbookView` does:

```js
/** @typedef {{ kind: 'word', prose: ReturnType<typeof leafDiff>, tracked: boolean, loadImage: Function }} WordView */
```

- **State.** A file git doesn't read as binary shows its line diff.
- **Sides.** It requests `content` for each side by `imageSides`, and reads each with `contentOf`. An absent side is null.
- **Fallbacks.** Each shows the file's sizes, with its line at the top:

  | Case | View |
  |---|---|
  | A side `tooLarge` or `notRegular` | `{ kind: 'lines', reason }`, as images and workbooks show it |
  | `readDocx` rejects with `tooMuchText` | `{ kind: 'lines', tooMuchText: true }` |
  | Any other `OfficeError` | `{ kind: 'lines', unreadableOffice: { kind: 'word', reason, part, line } }` |

- **The model.** `wordDiff` of the two documents makes the view.
- **`loadImage({ src, side })`** gives `pictureUrl` of that side's package. It's kept by side and part while the same file shows, as `markdownImages` keeps its images.
- **Reload key.** The working side's `working` output joins the section's reload key.
- **The one scroll.** `sectionView` returns `document` for `word`, and `estimatedHeight` gives `document` a screen, whatever the line counts, since git counts no lines of a binary file. The PDF and Slides views use the same estimate.

### `diff-view.js`

- **The body.** A `word` view draws its top lines, then `proseBlocks({ prose, docKind: 'word', words, loadImage, openRows, onToggleFold })`, in its own scroller, which joins `SCROLLERS`.
- **The top lines,** in order:
  - the fallback line, when there is one;
  - `word.tracked` when `tracked`;
  - notes and comments, all at the top, since the file has no rows.
- **Folds** open as the prose body's do, through `openRows`.
- **What doesn't show.**
  - Text selected in the view makes no quote.
  - Undo this and Keep this don't show.
  - The layout toggle is hidden.

  Comment in the header comments on the file.
- **Fallback lines:**
  - `tooMuchText` writes `views.tooMuchText`.
  - `unreadableOffice` writes its kind's `unreadable` text, or `unreadableAt` when it has a part. Its reason comes from `officeReasons`, else `tableReasons` for a zip's or XML's reason.

### `prose-view.js`

- **Lists.** An ordered list with a `style` numbers its items in it (`ol.type`). A container from the other side continues an open list only when its `style` matches too.
- **Underline.** An `underline` run shows underlined.
- **Placeholders.** A `placeholder` run shows as an inline box with `placeholders[kind]`. A deleted or inserted one is struck through or marked as text is.

Rendered Markdown and Reading view set none of these, so they show as before.

### `image-compare.js`

`placeholderReason` gives `images.format` for `{ reason: 'format', format }`, filled with the format.

### Catalog

`ToolCatalog`'s Product defaults turn `wordView` on, and Engineering's stays off.

### Words

In both vocabularies:

- **The chooser:** `views.document` ("Document") and `views.wordTitle`.
- **`views.tooMuchText`:** "A version of this file holds over 1 MiB of text, too much for {view}."
- **`word`:**
  - `tracked`: "This document holds tracked changes. They show accepted: insertions kept, deletions left out."
  - `unreadable`: "A version of this Word document can't be read: {reason}."
  - `unreadableAt`: "A version of this Word document can't be read: {reason}, in {part} line {line}."
- **`placeholders`:**

  | Key | Text |
  |---|---|
  | `chart` | Chart not shown |
  | `diagram` | Diagram not shown |
  | `shape` | Shape not shown |
  | `textBox` | Text box not shown |
  | `video` | Video not shown |
  | `sound` | Sound not shown |
  | `object` | Embedded object not shown |
- **`images.format`:** "{format} pictures don't show in Heres".
- **`officeReasons`:** `notWord`, "it isn't a Word document", and `notDeck`, "it isn't a PowerPoint deck".

### Docs

`docs/settings.md`, Word view:

- **What shows:** a Word document (`.docx`, `.docm`) shows as a formatted document read by the window from the file. That's its headings, paragraphs, formatting, links, lists numbered as Word numbers them, tables and pictures, with placeholders for what doesn't show.
- **Changes:** they show inline as in Rendered Markdown, and tracked changes in the file show accepted, with a line saying so.
- **Folds:** unchanged stretches fold as in Rendered Markdown.
- **Notes and comments** are on the whole file.
- **Fallbacks:** a version over 10 MiB, with over 1 MiB of text, or that can't be read shows the sizes with a line saying why.
- **Defaults:** on in Product mode.

## Verification

- **`node --test web/test/file-kinds.test.js web/test/image-compare.test.js web/test/changes-scroll.test.js`:**
  - `word`'s switch, chooser and labels in both vocabularies;
  - `offersView` true for a binary Word document, false for one git reads as text and for an LFS pointer;
  - `format`'s placeholder text;
  - the `document` estimate is a screen with and without line counts.

  Then every web test, so Rendered Markdown's, Reading view's and the Spreadsheet view's pass unchanged.
- **`swift test --filter ModesTests`:** Product's defaults include `wordView`; Engineering's don't.
- **`swift run make-fixtures`:** `modes.json` and `settings.json` change only by the default.
- **`scripts/build.sh debug`.**
- **Mock-mode review:**
  - **`?mock=office&mode=product`,** Tighten the dental cover wording:
    - the edited paragraph's struck and marked words;
    - "Formatting changed" on the bold sentence;
    - the renamed heading;
    - the added bullet and removed numbered item, with the lists numbered 1, a, i and from C;
    - the table's changed cell;
    - the logo before and after;
    - the EMF placeholder naming EMF;
    - the chart and text box placeholders;
    - a link's address on hover;
    - the fold between the two areas of change, opening on a click;
  - **Add the vet's suggested edits:** the tracked-changes line, with the insertion shown and the deletion left out.
  - **Start the office files:** the added document, unmarked.
  - **Add the claim form and old files:** `policy/wording-2019.docx`'s sizes with "it isn't a Word document".
  - **The uncommitted changes:** the edited word, in the diff pane and the one scroll.
  - **`?mock=office&mode=product&notes`:** the wording's note at the top of its document.
  - **`?mock=office&on=wordView`,** in Engineering mode: the chooser, choosing Info and back.
  - **Unchanged from before this step:**
    - `?mock=book&mode=product` and `?mock=book&on=renderedMarkdown,readingView`;
    - `?mock=data&mode=product`'s workbook.

## Left to later steps

- Comments on a paragraph, with its number: roadmap step 5.3, `renderer-comments`.
- Slides and PDFs: steps 7 and 8.

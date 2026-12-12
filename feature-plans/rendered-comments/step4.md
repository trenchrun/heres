# Step 4 — Comments on rendered prose

## Goal

In rendered Markdown and Reading view, the user selects text and comments on it, or clicks Undo this or Keep this on a change. Comment cards and the editor sit in a margin beside the document when it's wide enough, and under their blocks when it isn't. Each comment's quote is highlighted. While Screenshots is on, each new comment carries a screenshot of what the user saw. Product mode turns Screenshots on. This works in the diff pane and in each section of the one scroll.

## Files affected

| File | Change |
|---|---|
| `web/js/prose-view.js` | The margin layout, quote highlights, Undo this and Keep this on changes, the selected runs and their rectangle |
| `web/js/diff-view.js` | Places a prose file's comments with `placeProseComments`; passes the selection, highlight clicks and change actions through |
| `web/js/changes-scroll-view.js` | The same for each section: selected runs and change actions by section |
| `web/js/main.js` | Comments from a prose selection; Undo/Keep drafts; asking for and discarding screenshots |
| `web/js/review-view.js` | Cards show the quote, Screenshot, and Changed since |
| `web/js/review.js` | `screenshotPaths` of comments |
| `web/js/words.js` | The new texts, in both vocabularies |
| `web/css/app.css` | The margin, highlights, change actions and card parts |
| `Sources/GitCore/Modes.swift` | Product's default switches gain `screenshots` |
| `Tests/GitCoreTests/ModesTests.swift` | Product's default |
| `web/test/review.test.js` | `screenshotPaths` |
| `docs/settings.md`, `README.md` | Product's Screenshots default; comments on rendered text |

`swift run make-fixtures` rewrites the recorded modes replies.

## Change surface

### The prose view

`createProseView(root, callbacks)` gains callbacks, and `show` gains inputs:

| Input | Meaning |
|---|---|
| `comments.top` | Comment card nodes for the top, after the notes' |
| `comments.beside` | `[{ key, item, node, ranges }]`: a card or the editor beside an item, with the ranges to highlight; `key` is null for a new comment's editor |
| `current` | The current comment's key, whose highlight is stronger |
| `changes` | Whether changes offer Undo this and Keep this |

| Callback | Called with |
|---|---|
| `onPickComment(key)` | A highlight is clicked |
| `onChangeAction({ at, change, action, rect })` | Undo this (`'undo'`) or Keep this (`'keep'`) is clicked; `rect` is the change's rectangle in the page's viewport, in CSS px |

Its returned controls gain:

```js
/** The selection's runs in this view, in document order, and their bounding rectangle in the page's viewport; null when it holds none. */
selectedRuns() // → { runs: SelectedRun[], rect: { x, y, width, height } } | null
```

**States:**

- **Margin.** The view is at least 760 CSS px wide and has beside entries. The document takes the remaining width, and the margin is 280 px on its right.
  - Each beside node is placed at the top `stackCards` gives. Its anchor is its item's top in the view, and its height is its own.
  - The view lays out again on resize, after a fold toggles, and after an image loads.
- **Narrow.** It's under 760 CSS px wide. Beside nodes go under their item, after its notes, as cards do today.
- **No comments.** The document only, as today.
- **Highlights.**
  - Each beside entry's ranges are marked in its items' text. The marks follow the rule of step 3's `itemText`: images, controls, marks and checkboxes hold no text.
  - The current comment's marks are stronger.
  - A click on a mark calls `onPickComment`.
  - A new comment's editor marks its quote while it's open.
- **Change actions.** With `changes` on, pointing at a change shows Undo this and Keep this at its end. The change is a span of adjacent `del` and `ins` in a changed block, or a removed or added block. The buttons take no focus.
- **Selected runs.**
  - They come from the selection's text nodes within leaf blocks, in document order. Text in folds, cards, editors, marks, controls and images isn't collected.
  - A run is deleted when its text sits in a `del` of a changed block, or in a removed block.
  - The rectangle is the union of the selection's client rectangles.

### The diff view and the one scroll

- **Placement.** In a prose view, comments are placed with `placeProseComments(model.items, file, comments, rows)`:
  - `top` entries join the top cards;
  - `beside` entries become the prose view's `comments.beside`.

  Notes keep today's under-block placement.
- **`diff.selectedRuns()` and `scroll.selectedRuns(key)`** return the shown prose view's `selectedRuns()`, else null.
- **`onChangeAction` and `onPickComment`** reach `main.js` with the file's change, and the section's key in the one scroll.
- **Undo this and Keep this** show (`changes` on) when Reviews is on, no editor holds text, and the file's prose status is `changed`.

### The page (`main.js`)

- **`addComment` and the header's Comment.**
  1. When the acted view shows prose and `selectedRuns()` isn't null, the comment is on the selection: `commentFromSelection`'s place and file, plus `selectionFields`.
  2. A refusal shows as a notice.
  3. With no runs, it's a file comment, as now.
- **Screenshots.** While `screenshots` is on, the page asks for `screenshot {view: "page", rect}` before the editor opens. `rect` is the selection's, or the change's.
  - The path goes into the comment's `screenshot`.
  - A failure shows `words.review.screenshotFailed` with the error, and the comment goes on without one.
- **Undo this and Keep this.**
  1. `addRefusal` is checked first.
  2. `changeDraft` gives the draft's fields and text. With the screenshot, if any, it's added as a draft at once.
  3. The draft becomes the current comment.
- **Discarding.** These call `discardScreenshots` with `screenshotPaths` of the comments that go:
  - cancelling a new comment's editor;
  - deleting a draft;
  - closing the review, which discards its drafts' and its sent comments' screenshots.

  A failed discard is logged to the console only. The window's close deletes whatever is left.
- **Stepping and revealing** a quote comment scroll its card and its first highlight into view, in the diff pane or its section.

```js
/** The screenshot paths of comments, for discarding them. */
export function screenshotPaths(comments) // → string[]

bridge.request('discardScreenshots', { paths: screenshotPaths(removed) });
```

### Cards

`commentCard` takes `words` and shows:

- the quote under the header, in quotation marks, clamped to three lines. A quote on `old` is styled as removed text;
- "Screenshot" (`words.review.screenshot`) beside the state, when the comment has one;
- `words.review.changedSince` as its badge when it's located `changedSince`: "Outdated" in git words, "Changed since" in plain words.

### Product's default

`productSwitches` gains `screenshots`. Engineering's stays off.

## Verification

- `node --test`:
  - `review.test.js`: `screenshotPaths`;
  - existing suites, with the tools tests for the new default where they list Product's switches.
- `swift test`: ModesTests checks Product's default switches include `screenshots`, and Engineering's don't.
- `swift run make-fixtures`: only the modes fixtures change.
- **Mock-mode review of `?mock=book&mode=product`, window at least 1,100 px wide:**
  - In a changed chapter, a selection across two paragraphs gives a comment. The editor sits in the margin beside the first paragraph, with the quote highlighted. Saved, the card shows the quote and Screenshot, and `globalThis.heres.screenshots.taken` holds one path.
  - Only deleted words give a quote styled as removed.
  - Several comments on nearby paragraphs stack without overlapping.
  - A click on a highlight makes its card current.
  - Undo this and Keep this appear on a change and add drafts at once.
  - Cancelling an editor, deleting a draft and closing the review list their paths in `discarded`.
- **Mock-mode review of `?mock=book&on=renderedMarkdown,readingView`** at 1,100 px and at 700 px wide: the margin at the wider width, and cards under their blocks at the narrower one.
- **Mock-mode review of `?mock=book&mode=product&notes`:** notes stay under their blocks beside margin comments.
- **Mock-mode review of `?mock=book&mode=product&screenshotError`:** the notice, and the comment saved without Screenshot.
- **Mock-mode review of `?mock`:** the line diff and its comments are unchanged.
- `scripts/build.sh debug`.
- **Launch, asked first:** the debug build in Product mode, on a scratch repository in the scratchpad: a Markdown file committed, then a commit changing two of its paragraphs. Check:
  - a comment on selected text writes a PNG in `screenshots/`, cropped around the selection;
  - cancelling one deletes its file;
  - closing the window deletes the rest.

## Left for later

- Website comments: step 7.
- Comments on newer versions: step 8.

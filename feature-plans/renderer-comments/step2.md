# Step 2 — Comments on Word documents

## Goal

The Word view draws through the prose view, as rendered Markdown does. So a Word document gets the comment margin, quote highlights, text-selection comments, and Undo this and Keep this on its changes. Its comments carry `paragraph` instead of lines, since a `.docx` has none an agent can use. They also show on newer versions of the document, by their quote.

The page also learns how every new place reads: card labels, and Copy as message lines for cells, settings, notebook cells, paragraphs, PDF pages and slides. Later steps make those comments.

## Files affected

| File | Change |
|---|---|
| `web/js/prose-comments.js` | Word's rules: `paragraph` in place of `lines` and `diffLines`, finding a quote near its paragraph, a comment on a paragraph without a quote |
| `web/js/review.js` | The comment typedef's new fields; `partLabel`; `commentLabel` for comments with a part |
| `web/js/review-message.js` | A place line for each part, and a values block |
| `web/js/words.js` | The labels' texts, in both vocabularies |
| `web/js/diff-view.js` | The Word view through the prose view, with its comments, changes and selection |
| `web/js/main.js` | Comments and Undo/Keep drafts from the Word view, with `paragraph` |
| `web/test/prose-comments.test.js` | Word's rules, on small documents and on the `office` set |
| `web/test/review.test.js` | `partLabel` and `commentLabel` for each part |
| `web/test/review-message.test.js` | Each part's lines and the values block |

## Change surface

### Word's prose rules (`prose-comments.js`)

The selection and change rules take an option for Word:

```js
/** A selection's comment fields: quote, side, and lines and diffLines, or paragraph in a Word document; or the notice refusing it. */
export function selectionFields(items, file, runs, words, { word = false } = {})
/** A change's draft: its fields and text, for 'undo' or 'keep'; or the notice refusing a block of more than 400 lines. */
export function changeDraft(items, file, at, change, action, words, { word = false } = {})

const selected = selectionFields(prose.items, file, prose.runs, state.words, { word: shown.view.kind === 'word' });
```

**In a Word document:**

1. **The quote and side** follow the prose rule, as in rendered Markdown.
2. **`paragraph`** is the paragraph number of the side's leaf of the first item the quote's runs are in: `item[side].paragraph` for a changed item, else `item.block.paragraph`.
3. **No `lines` or `diffLines`**, since the items' rows are the synthetic patch's. No selection is refused for its length.
4. **A change's draft** carries `side` and `paragraph`, with `quote` when the change has text. A change of pictures alone has no quote. Its side is the one the change's quote would take: `new` when the change inserts anything, else `old`.

**Finding a comment in a Word document:**

1. **A quote** is searched in the side's text, as `locateQuote` does without `diffLines`. Among several matches, the one whose first item's leaf has the paragraph nearest the comment's `paragraph` wins, the earlier on a tie.
2. **A comment with `paragraph` and no quote** goes beside the first item whose leaf on its side has that paragraph, without ranges. Without one, it goes to the top as Changed since.
3. **On another version** (`{ elsewhere: true }`) the quote is searched on `new`, and the first match wins, as now.

`placeProseComments` treats a comment with a quote or a `paragraph` as placed by these rules. File comments go to the top, as now.

### Labels (`review.js`)

```js
/** A comment's place in a file view as a card names it, such as "Budget · B4:C6" or "Slide 4"; null for a comment without a part. */
export function partLabel(comment, words)
```

| Part | Label |
|---|---|
| `sheet` and `range` | `Budget · B4:C6`; either alone, `Budget` or `B4:C6` |
| `setting` | Its segments joined by `words.settings.separator`, keys as they are and positions as `pathLabels` names them: "item 2" in plain words, `[1]` in git words, such as `plans › item 2 › price` |
| `cell` | `words.review.onCell`: "Cell 3" |
| `paragraph` | `words.review.onParagraph`: "Paragraph 12" |
| `pdfPage` | `words.review.onPdfPage`: "Page 3" |
| `slide` | `words.review.onSlide`: "Slide 4" |

- `commentLabel` names a comment with a part by `partLabel`. In the details pane it's preceded by the file: `budget.xlsx · Budget · B4:C6`.
- A Word comment with a quote, beside its text in the margin, is named by its file, as a prose comment with a quote is.
- The comment typedef gains `sheet`, `range`, `values`, `setting`, `cell`, `cellId`, `paragraph`, `pdfPage` and `slide`, as step 1 codes them. `reviewParams` sends them as they are, dropping absent ones as now.

### Copy as message (`review-message.js`)

After the heading and before the quote, a comment with a part gets one place line. It ends with " of the old version" when `side` is `old`:

| Part | Line |
|---|---|
| `sheet` and `range` | `Cells B4:C6 on sheet “Budget”`; `Sheet “Budget”`; `Cells B4:C6` |
| `setting` | ``Setting `["plans",1,"price"]` ``: the path as compact JSON |
| `cell` | ``Notebook cell 3 (id `a1b2`)``, without the id when it has none |
| `paragraph` | `Paragraph 12` |
| `pdfPage` | `PDF page 3` |
| `slide` | `Slide 4` |

**Values** follow as a fenced block:

- one line per row, cells separated by a tab;
- at most 20 rows, then "…";
- the fence is one backtick longer than the longest run in it, and at least three, as the diff block's.

The diff lines and the text follow as now.

### The Word view (`diff-view.js`)

- **Drawing.** The Word view draws through the prose view (`prose.show`) with `docKind: 'word'`, as `renderProse` draws Markdown. Its top shows the tracked-changes line first, then the top cards.
- **Comments** are placed by `placeProseComments` with the file's comments and older ones. Notes stay at the top, since they're on the whole file.
- **Changes.** Undo this and Keep this show on the document's changes while comments can be added, no editor holds text, and its status is `changed`.
- **Selection.** `selectedRuns()` returns the Word view's runs, as it does for prose.
- **`onChangeAction` and `onPickComment`** reach the page as they do for prose.
- **The one scroll's sections** follow, since each is a diff view.

### The page (`main.js`)

- **Comments.** The acted prose view may be a Word view: `addComment` takes its runs and passes `{ word: true }` to `selectionFields`.
- **Drafts.** `addChangeDraft` passes `{ word: true }` to `changeDraft` for a Word view.
- **Screenshots** are taken as for prose: of the selection's or the change's rectangle.
- **Older comments** reach the Word view as they reach prose views.

## Verification

- `node --test`:
  - `prose-comments.test.js`, on Word leaves built by hand:
    - a selection in one paragraph and across two, giving the first's `paragraph` on each side;
    - deleted words only giving `old` and the old leaf's paragraph;
    - a long selection not refused;
    - a change with text, and one of pictures alone, without a quote;
    - finding the nearest of two matches by paragraph;
    - a paragraph-only comment beside its item, and Changed since without one.
  - `prose-comments.test.js`, on the `office` set's recorded `policy/wording.docx` versions read by `docx.js`: a quote taken from the tightened paragraph is found again in its own diff, and, with `elsewhere`, in the edited working tree's.
  - `review.test.js`: `partLabel` for each part in both vocabularies, and `commentLabel` in the details pane.
  - `review-message.test.js`: each part's line; " of the old version" on `old`; the values block with a tab between cells, cut at 20 rows, and fenced past a run of backticks.
  - Existing prose and Markdown tests unchanged.
- **Mock-mode review of `?mock=office&mode=product`,** window at least 1,100 px wide, on "Tighten the dental cover wording":
  - a selection in a changed paragraph opens the editor in the margin beside it, with the quote highlighted, and Screenshot in `globalThis.heres.screenshots.taken`;
  - Undo this and Keep this show on a change and add drafts at once;
  - after Send Review, `globalThis.heres.lastReviewSent` shows `paragraph` and `side`, and no `lines`;
  - Copy as message names "Paragraph" for each;
  - on the uncommitted changes, the comment shows "From your review of …" where its quote still is;
  - the tracked-changes line still shows on "Add the vet's suggested edits".
- **Mock-mode review of `?mock=office&on=wordView`** in Engineering mode: the same, in git words.
- **Mock-mode review of `?mock=book&mode=product`:** rendered Markdown's comments unchanged.

## Left for later

- Comments on tables, settings, notebooks, slides and PDF pages: steps 3 to 7.

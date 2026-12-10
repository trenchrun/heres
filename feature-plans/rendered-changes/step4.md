# Step 4: Rendered Markdown and Reading view in the diff pane

## Goal

A Markdown or text file shows in the diff pane as a document with its changes marked inline, when its view's switch is on. Its header's chooser switches between the line diff and the view, and the choice sticks for that kind of file in the repository's mode. Notes and comments with lines go under the block that holds them, and `--lines` targets highlight their blocks. Product mode turns both views on.

## Files affected

| File | Change |
|---|---|
| `web/js/prose-view.js` | New: draws the prose model's items, folds, marks and cards |
| `web/js/diff-view.js` | The header's chooser; the body draws rows, a prose view or a state; prose placements and targets |
| `web/js/file-kinds.js` | `chooserState` |
| `web/test/file-kinds.test.js` | `chooserState` |
| `web/js/main.js` | Loads the whole-file patch for a file shown by its view, falls back when it's too long, reloads the shown file when its view's switch changes, sends `setTool` from the chooser |
| `web/js/words.js` | The chooser's labels and title, folds, Formatting changed, the fallback line, in both vocabularies |
| `web/css/app.css` | The chooser, the reading layout, marks, folds |
| `Sources/GitCore/Modes.swift` | Product turns on `renderedMarkdown` and `readingView` |
| `Tests/GitCoreTests/ModesTests.swift` | Product's defaults |
| `web/test/fixtures/modes.json` | Re-recorded |
| `docs/settings.md` | Rendered Markdown and Reading view, on in Product mode |

## Change surface

### Loading (the requests the page sends)

| Shown | Requests |
|---|---|
| A commit's or a range's change, its view on | `fileDiff { hash, parent, path, oldPath?, full: true }`, and `blobs` as today |
| An uncommitted tracked change, its view on | `uncommittedDiff { parent, path, oldPath?, full: true }`, and `blobs` as today |
| An untracked file, its view on | `untrackedDiff { path }`, as today |
| Otherwise | as today |

- `full` is sent only when true, so the existing recordings keep matching.
- The whole-file patch goes through `classify` as today. When its state is `text` or `large` and the raw patch is at most 1 MiB, the file shows by its view if `proseDiff` gives `whole: true`. The 3,000-line limit doesn't apply to views.
- **Fallback.** A patch over 1 MiB, or one that isn't whole, loads the patch with hunks and shows the line diff, with the fallback line above it.
- Other states show as today.
- The live reload's key includes the whole-file patch, as it includes today's patch.

### `file-kinds.js`

```js
/** The header's chooser for a change in the window's tools: its switch, two options with labels, the chosen one and a title; null when it doesn't show. */
export function chooserState(change, result, tools, words);
```

| Kind | Option off (git terms / plain words) | Option on |
|---|---|---|
| Markdown | Diff / Lines | Rendered / Formatted |
| Text | Diff / Lines | Reading / Reading |

- **Title:** "Markdown files show this way in Product mode." Each option names the kind and the window's mode.
- Step 5 adds the image and SVG rows.

### The diff view

```js
/** Shows a change as its classification says, by `view`, with the file's notes of a set of `count`, comments and editor; selects or highlights a target. */
show(change, file, result, lineTarget = null, cards = {}, view = { kind: 'lines' });
```

- **`view`:**
  - `{ kind: 'lines', tooLong?: true }`;
  - `{ kind: 'prose', prose, docKind: 'markdown'|'text' }`, where `prose` is `proseDiff`'s result and `file` is the whole-file patch.
- `update(…)` takes the same `view`.
- **`setChooser(state)`** shows `chooserState`'s result in the header, or hides the chooser for null. It is disabled while a choice is pending.
- **The callback `onChooseView(tool, on)`** reports a click on the other option.
- **While a prose view shows:**
  - the layout toggle is hidden;
  - `selectedRows()` returns no rows, so Comment and the diff menu act on the file;
  - `select`, `revealNote` and `revealComment` work on the prose view's blocks and cards.

### The prose view (`prose-view.js`)

```js
/** Draws a prose model in `root`: items, folds, marks and cards under items; returns the view's controls. */
export function createProseView(root, { onToggleFold });
```

Inputs: the prose model, the document kind, the window's words, cards by item index and at the top, the item indices to highlight, and the opened folds' rows.

| State | Shows |
|---|---|
| Changed document | Items in order. Unchanged blocks plain. Changed pairs inline: delete segments struck through in the removed colour, insert segments in the added colour. Removed blocks struck through and faded with a removed bar, added blocks with an added bar. A pair marked `formatting` carries "Formatting changed". Folds show as a "12 unchanged paragraphs" button that opens the fold in place |
| Added document | The document plain, with no marks |
| Removed document | The whole document as removed |
| Highlighted | The target's blocks highlighted, their folds open, the first scrolled into view |
| Cards | File-level notes and comments at the top. Line ones under the item holding the last of their rows |

- **Markdown blocks:**
  - headings by level;
  - quotes and nested lists from their containers, with ordered lists numbered from their start;
  - task items with disabled checkboxes;
  - tables with their alignment;
  - code blocks monospaced with their info string;
  - front matter as a monospaced block labelled "Front matter";
  - HTML leaves as monospaced text;
  - rules as rules.
- **Links:** styled as links, with the address as the title and no `href`.
- **Images:** shown by their alt text until step 5.
- **Safety:** everything is built with `textContent`, never `innerHTML`.
- **Text documents** keep their line breaks.
- **The reading layout:** a readable line length and larger text than the diff.
- **Opened folds** stay open when the same file redraws, for a reload or new cards: the view passes their rows to `foldItems` as kept rows.

### Placement and targets

- Notes and comments are placed on the whole-file patch with `placeNotes` and `placeComments`, rows on. A placement's position, `hunk:index`, maps to `itemOfRow(items, index)`.
- A line target's rows come from `targetPositions` on the whole-file patch, and their items are highlighted.
- The rows of placed cards and of the target are kept open in `foldItems`.

### The chooser's choice

```js
await bridge.request('setTool', { tool: chooser.tool, on: !chooser.on });
```

- The view changes when `modeChanged` brings the new tools.
- When the tools change the shown file's view, the file loads again in its new view.
- A failure shows as a notice: "Rendered Markdown couldn't be turned on: <message>", or "turned off".

### Product's defaults

`productSwitches` adds `renderedMarkdown` and `readingView`.

## Verification

- `node --test web/test/file-kinds.test.js`: `chooserState` for each kind in both vocabularies and modes, on and off, and null for other kinds and the hidden states.
- `node --test web/test/words.test.js`: the new entries in both vocabularies, with no git term in plain words.
- `swift test --filter ToolCatalogTests`: Product's switches include the two views.
- `swift run make-fixtures` changes only `modes.json`: Product's `mode` reply and the `modes` reply.
- **Mock-mode review** of `?mock=book&on=renderedMarkdown,readingView` (Engineering):
  - Tighten the opening chapter's chapter 1: changed words, the rewrapped paragraph unmarked, the removed and added paragraphs, the formatting mark;
  - its `notes.txt` in Reading view;
  - Add chapter two as an added document: front matter, table, code, nested and task lists, links with their titles, images by alt text, the `<span>` as text;
  - Revise chapter two's table cell, added row, checked task and heading;
  - Fix a date in the appendix's folds, opening one;
  - the chooser switching chapter 1 to Diff and back, with the title naming Engineering;
  - the uncommitted chapter 1, with `&navigate=uncommitted`, rendered from its whole-file patch;
  - the layout toggle hidden for a rendered file.
- **Mock-mode review** of `?mock=book&mode=product`: the same files shown Formatted and in Reading view, in plain words.
- **Mock-mode review** of `?mock=book&mode=product&notes`:
  - the table-row note under its row;
  - the removed paragraph's note under the removed block;
  - the appendix note opening its fold;
  - the `notes.txt` note.
- **Mock-mode review** of `?mock=book&mode=product&navigate=<Revise chapter two's hash>&file=chapters/02-the-harbour.md&lines=<the added row's line>`: the row highlighted and scrolled into view.
- **Mock-mode review** of `?mock&mode=engineering`: the scripted set's diffs as today. Its Markdown and text files gain the chooser, set to Diff. `big.txt` (4,000 lines, under 1 MiB) turned to Reading renders whole, without the line diff's 3,000-line limit.
- **Mock-mode review** of `?mock&mode=product`: the scripted set's Markdown and text files shown by their views from the recorded whole-file patches.

## Tests changed

| Test | Change | Reason |
|---|---|---|
| `ModesTests.swift` `productHasItsDefaultSwitches` | Also expects `renderedMarkdown` and `readingView` on | Product's new defaults |

## Left to later steps

Images in rendered Markdown, and the image and SVG chooser rows: step 5. The diff view embedded in the one scroll: step 6.

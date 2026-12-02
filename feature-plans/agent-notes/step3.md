# Step 3 — Notes in the page

## Goal

The page shows a note set:
- a bar to step through it;
- a card for each note on what the window shows, in the diff or the details pane, with its Markdown drawn;
- stepping that shows each note as a target would;
- and the current note in the selection report.

In mock mode, `?mock&notes` shows every placement.

## Files affected

- `web/index.html`: a container for the notes bar, below the toolbar and the sync error.
- `web/css/app.css`: the bar, the cards and the current card's highlight, in light and dark.
- `web/js/notes-view.js` (new): `createNotesBar` and `noteCard`.
- `web/js/diff-view.js`: cards in the diff.
- `web/js/details-view.js`: cards below the details.
- `web/js/main.js`: the note set's state, arrival, stepping, placement updates, the report's `note`, and the `nextNote` and `previousNote` commands.

## Change surface

### Views

```js
/** Creates the notes bar; `onStep` gets -1 or 1, `onShowCurrent` runs on a click on the position, `onClose` on the close button. */
export function createNotesBar(root, { onStep, onShowCurrent, onClose })   // → { show({ title, current, count }), hide() }

/** Builds a note's card: its number of `count`, its label and its text drawn from `parseMarkdown`; `onSelect` gets the number on a click. */
export function noteCard(note, { label, count, current, onSelect })   // → HTMLElement
```

**Notes bar:**
- **Hidden** without a set.
- **Shown** with the title, or "Notes from your agent" without one.
  - The position reads "3 of 7"; clicking it calls `onShowCurrent`.
  - Previous is disabled on the first note, and next on the last.
  - Close calls `onClose`.
  - Its buttons take no focus on mousedown, as the toolbar's toggles don't, so the log keeps it.

**Card:**
- It shows the number ("3 of 7"), the label, and the text: paragraphs with their line breaks, lists, code blocks, inline code, bold and italic. All text goes in through text nodes.
- The current card is highlighted.
- A click calls `onSelect`. A card isn't part of a text selection, so it is neither copied nor counted in the report's lines.

**Diff view.** Its options gain `onSelectNote(number)`. The notes passed in are the shown file's, as `notesByPane` sorts them.
- `show(change, file, result, lineTarget = null, notes = [])` and `update(change, file, result, notes = [])` draw `placeNotes`' result for the file. `rows` is true only while the diff shows its rows.
- `setNotes(notes)` replaces the shown file's notes and redraws in place. Like `update`, it keeps the scroll position and a large diff the user has shown, and drops the text selection.
- `setCurrentNote(number | null)` moves the highlight without redrawing.
- `select(lineTarget)` selects a target's rows in the shown diff and scrolls to them, as `show` does for a target.
- `revealNote(number)` scrolls the note's card into view.

States:
- **Rows** (unified):
  - each `under` card follows its row;
  - cards ending on the same row stack in the set's order;
  - cards wrap at the diff's visible width and stay in view when it scrolls sideways.
- **Rows** (split):
  - a card goes in its side's column, under the split row holding its line;
  - the other column holds an empty block of the same height under the same split row, so the rows on both sides stay aligned, also after the window resizes;
  - cards wrap at their column's visible width.
- **Top:** `top` cards come above the rows, or above the state view (binary, LFS, mode only, empty, the large-diff gate, no content changes).
- **A large diff the user reveals** redraws with its cards under their rows.
- **Without notes**, the diff is drawn as today.

**Details view.** Its options gain `onSelectNote(number)`.
- `setNotes(entries, kind)` draws a card for each `{ note, unchanged }` below the pane's content, labelled by `noteLabel` with placement `details`. `setCommit`, `setUncommitted`, `setRange`, `clear`, `showLoading` and `showError` keep the cards; `setNotes([])` removes them.
- `setCurrentNote(number | null)` moves the highlight.
- `revealNote(number)` scrolls the card into view.

### Page behaviour (`main.js`)

**State:** `notes: null | { title, notes, current }`, where `notes` carries each note's `number`. `NO_SELECTION` gains `note: null`.

**Arrival:**
- `takeNavigation` splits into the request and `applyTarget(target)`, which applies a target as today.
- A reply with `notes` replaces any open set, numbers the notes from 1, shows the bar, and shows note 1.
- `navigateToPending` keeps its loads in a function that stepping calls too.

**Showing note n** (arrival, previous, next, the position, a card click):
1. `current` becomes n. The bar, the cards' highlight and the report update.
2. A card click stops here: its note is already in view.
3. When `isShowing` holds for the note and the file's diff has loaded, the diff isn't reloaded:
   - a note with lines gets its lines selected with `diff.select`, with `takeLineTarget`'s notices;
   - then its card is revealed, in the diff or the details pane.
4. Otherwise, when `keepsRange` holds, the range stays open. The note becomes the commit target, and `navigate()` runs on the loaded log: it shows the commit in the range's log, with the note's file and lines.
5. Otherwise the note applies as a target through `applyTarget`, with the loads a navigation makes. It opens or replaces a range, closes one for a target without a base, turns on the Uncommitted mode, or selects a commit, with the existing notices. Its card is revealed once its diff or details show.

**Placement updates.** Notes are placed again whenever any of these change:
- what the window shows: the view, the selected commit and its compared parent, the range;
- the shown changes: a commit's, once they load, which `main.js` now keeps, or the uncommitted or range changes as they load;
- the shown file's diff, including each refresh in the Uncommitted mode and a working-tree range;
- the set, or its current note.

Each placement does three things:
- `notesOn` for the shown place, then `notesByPane` with the shown changes;
- `details.setNotes` with the details entries;
- the diff view gets the shown file's notes, through `show`, `update` or `setNotes`.

While a commit's changes are still loading, the details pane shows the file-less notes, and no note is marked unchanged yet.

**Report.**
- `note` is `reportedNote(notes, current, shown, shownFile)`, updated with the placements and when the shown file changes. It goes out with `setSelection` and in a Send.
- `NO_SELECTION`, sent with no commit and the Uncommitted mode off, has `note: null`.

**Commands:**
- The `nextNote` and `previousNote` command events step by 1 and -1, and do nothing at the ends.
- Without a set, they show the notice "There are no notes from your agent."
- Close clears the set: it hides the bar, removes the cards and sets the report's `note` to null.

## Verification

- `node --test 'web/test/**/*.test.js'` passes. Any decision this step needs beyond step 2's goes into `notes.js` with a test, not into a view.
- Mock-mode review in Safari (`scripts/dev.sh`, then `?mock&notes`), in light and dark:
  1. **Arrival:**
     - "Edit main" is selected;
     - the bar reads "A tour of the scripted repo", "1 of 13", with previous disabled;
     - note 1's card is highlighted in the details pane, labelled "On this commit", with its paragraph and list drawn;
     - the log has focus.
  2. **Notes 2 to 6,** in `src/app/main.txt`, in both layouts (⌘D):
     - notes 2 and 3 are stacked under line 3, and note 4 is under the removed line, in the old column in the split layout;
     - note 5 is under line 6, with the "Only some of lines 5–9" notice;
     - note 6 is at the top, marked not in the diff, with its notice;
     - stepping between them doesn't show "Loading diff…";
     - the split rows stay aligned after resizing the window.
  3. **Note 7:** "`README.md`, which this commit doesn't change" in the details pane, with the commit's "isn't changed" notice.
  4. **Note 8** opens the range with its card under line 21, and its code block is drawn.
  5. **Notes 9 to 11:**
     - **9** keeps the range open, selects "Copy main" in the range's log, and puts its file card at the top;
     - **10:** `assets/logo.png`'s card is above the binary state;
     - **11** is above the Large diff gate. After Show diff, the card is under line 2002 and lines 2000–2002 are selected. Its long paragraph wraps at the pane's width.
  6. **Note 12** replaces the range with the working-tree range. **Note 13** closes it and turns on the Uncommitted mode. Note 13's heading, link, quote and HTML show as typed. Next is disabled.
  7. **The bar:**
     - clicking a card makes it current;
     - after choosing another commit, the position shows the current note again;
     - its buttons leave the log focused, so ↑ and ↓ still move;
     - close removes the bar and every card.
  8. **Selection:**
     - Lines selected across a card leave its text out of a copy, and out of `heres.lastSelection.lines`.
     - `heres.lastSelection.note` is set while the current note is shown, and null after choosing another commit.
     - With note 1 current, it stays set whichever "Edit main" file shows.
  9. **Commands,** from the console:
     - `heres.onEvent({type: 'command', name: 'nextNote'})` and `previousNote` step;
     - on `?mock` without `notes`, they show "There are no notes from your agent."
  10. **Without notes** (`?mock`), the diff, details and selection behave as before.

## Left to later steps

- The app delivering sets, and the View menu's commands: step 4.

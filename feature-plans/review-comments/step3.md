# Step 3 — The review in the page

## Goal

The user writes, edits and deletes comments, steps through them, and sends the review. Replies show on the cards as they arrive. Everything runs in mock mode on step 2's data, with `?agent` playing the agent.

## Files affected

- `web/js/review-view.js` (new): the review bar, comment cards and the editor.
- `web/js/diff-view.js`: draws comment cards and the editor beside note cards; the header's Comment button; `selectedRows()`; current and revealed comment cards.
- `web/js/details-view.js`: comment cards below the details, beside note cards.
- `web/js/main.js`: the review's state, the commands, Send Review, stepping, replies, reporting to the bridge, and notices.
- `web/index.html`: the review bar's element, `<div id="review" hidden>`, after `#notes`.
- `web/css/app.css`: the bar, cards in each state, and the editor.
- `web/test/review.test.js`: only if this step moves more decisions into `review.js`.

## Change surface

### `review-view.js`

```js
/** Creates the review bar; each callback runs on its control. */
export function createReviewBar(root, { onStep, onShowCurrent, onSend, onClose, onDiscard, onKeep })
//   → { show({ position, count, countsText, drafts, confirming }), hide() }
/** Builds a comment's card. */
export function commentCard(comment, { label, located, current, quoted, onSelect, onEdit, onDelete })
/** Builds the editor for a new comment or a draft. */
export function commentEditor({ label, text, caret, focused, onInput, onSave, onCancel })
```

**The bar** is hidden without a review. It shows:
- **The title** "Your review".
- **The position:** "2 of 5" while a comment is current, else "5 comments" (or "1 comment"). Clicking it shows the current comment again.
- **Previous and next.** With no current comment, next goes to the first in step order and previous to the last. At the ends they are disabled.
- **The counts:** `countsText`.
- **Send:** "Send 2 comments" or "Send 1 comment", enabled while there are drafts. Without drafts it reads "Send Review", disabled.
- **The close button.**

While `confirming`, the counts and Send give way to "Discard 2 unsent comments?" with Discard and Keep. As with the notes bar, the bar's buttons take no focus.

**A card** has:
- **The header:** "Comment 3" (or "Draft"), the label, and a state badge:
  - Draft;
  - Sent, with no reply;
  - Addressed, with a reply that addressed it;
  - Answered, with a reply that didn't.
- **An Outdated badge** beside the state when `located.state` is `outdated`.
- **The text,** drawn with `parseMarkdown` as note text is.
- **The reply,** under the text, as "Your agent:" followed by its Markdown.
- **The quoted lines,** when `quoted` (the card isn't under its lines): `diffLines` with their signs and numbers.
- **Buttons:** drafts have Edit and Delete. Sent comments have none.
- **Highlighting:** the current comment's card is highlighted, and clicking a card makes it current.
- **Distinct from notes:** comment cards and note cards look different, so the user's words and the agent's don't blur.

**The editor:**
- a text area and the label of where the comment goes;
- Save (⌘↩ in the text area), disabled while `checkText` refuses, with its reason shown under the area;
- Cancel. Esc cancels when the text is empty or unchanged from the draft it edits.
- `onInput` reports the text and caret on every change.
- Built with `focused`, it takes focus and restores the caret.

### Diff and details views

- **Diff view inputs:**
  - `setComments(comments, count, editor)` replaces the shown file's comments (in step 2's comment shape) and the editor state. The editor state is `{ key, place, text, caret, focused } | null`, where `key` is a draft's or null for a new comment.
  - It redraws in place as `setNotes` does, and does nothing when nothing changed.
- **Placement:**
  - The view places comments with `placeComments`, beside notes: under the same row, notes come first.
  - In the split layout, comment cards go in their side's column. The other column's block keeps the rows aligned, as for notes.
- **The editor:**
  - For a new comment, it sits where that comment's card would.
  - For a draft, it replaces the draft's card.
  - It is redrawn on every render with its text, caret and focus. That way a refresh of the uncommitted changes, or a new patch through `update`, keeps what the user is typing.
- **Header button:** the header gains a Comment button, `onAddComment`, while a file is shown. It takes no focus, so the text selection stays.
- **`selectedRows()`** returns `{ positions, column }`:
  - `positions` are the diff lines with selected text, as reported to `onSelectLines`;
  - `column` is `'old'` or `'new'` for a selection in one column of the split layout, else null.
- **Cards and reveals:** `setCurrentComment(key)` and `revealComment(key)` work as their note counterparts. Cards and the editor stay out of line selection and copying, as note cards do.
- **Details view:** `setComments(entries, kind, count)` draws comment cards below the note cards, labelled by `commentLabel` for the details pane, with quoted lines. It also gains `setCurrentComment` and `revealComment`.

### `main.js`

- **State:** `review` (step 2's `Review`, or null), `currentComment` (a key, or null), `editor` (as above, or null), `confirmingClose`, and `commentReveal`: the comment whose card waits to be revealed once it shows.
- **Add Comment** runs from the `addComment` command event, the header button, and nothing else in this step:
  1. Flush the diff's selection.
  2. Refuse with `addRefusal`'s notice.
  3. Otherwise `commentFromSelection` on `shownPlace()`, the shown change and `diff.selectedRows()`, refusing with its notice.
  4. Otherwise open the editor there, focused.
- **Save** adds or updates the draft, makes it current and closes the editor.
- **Edit** opens the editor on the draft.
- **Delete** removes the draft. The current comment moves to the next in step order, or none.
- **Send Review** runs from the `sendReview` command event and the bar's button:
  - It refuses with "Finish the comment you're writing first." while `editor` has text.
  - It refuses with "Write a comment to send a review." without drafts.
  - Otherwise it calls `numberDrafts`, then `sendReview {review: reviewParams, sent, drafts: unsentCount}`. On success the drafts become sent, with the notice "Review sent to your agent." On failure the drafts stay as they were, with "Your review couldn't be sent: <message>".
- **Reporting:**
  - `setReview {review: reviewParams(review), drafts: unsentCount(review, editor)}` is sent whenever either part changes, including on close (`review: null`).
  - The editor's text going from blank to not blank, or back, changes `drafts`.
  - A failure shows "Your review couldn't be shared with agents: <message>".
- **Stepping** runs from the bar, the `previousComment` and `nextComment` command events, and a click on the position:
  - It makes the comment current and shows its place as `showNote` shows a note's. That means in place when the window shows it already, otherwise applied as a target. That covers a commit, the Uncommitted mode, or opening its range.
  - Once the diff shows, it selects the comment's located lines with `lineSelection`, when they are in place or moved, and reveals its card.
  - Without a review, the notice is "There are no comments in your review."
- **Closing:**
  - Without drafts, the close button ends the review.
  - With drafts, it sets `confirmingClose`. Discard ends the review, and Keep clears the confirmation.
- **Replies:** on the `replies` event, `takeReplies` runs, and `applyReplies` takes each batch in order. Notices:
  - "Your agent replied to comment 3." or "Your agent replied to comments 3, 4 and 6.";
  - "Your agent replied to a review you closed.";
  - "Your agent replied to comment 9, which isn't in your review.";
  - "Your agent's replies couldn't be read: <message>" when the request fails.
- **Placing:**
  - Comments are placed wherever notes are placed: `placeNotes()` and the diff's `show` and `update`.
  - They use `notesOn` and `commentsByPane` over the review's comments, so each place shows its own.
- **Keys:**
  - The document's ⌘↩ handler leaves events from the editor to the editor.
  - The page handles ⇧⌘↩ as Send Review when a text field has focus, as it handles ⌘↩.

## Verification

Run `node --test 'web/test/**/*.test.js'`. Then review in mock mode: run `scripts/dev.sh` and open the printed URL in Safari with `?mock&agent`. Check each of these, in both layouts where it applies:

1. **The Uncommitted mode:**
   - A comment on `src/helpers.txt`'s ALPHA line and another on ZETA.
   - A comment on `src/app/main.txt`'s new line 3 and another on its old line 3, in the split layout's old column.
   - A comment on `notes/todo.md`'s first two lines.
   - A file comment on `assets/logo.png` (binary).

   For each: the card's place, label and Draft badge. Edit and Delete work, and so do the refusals: two hunks, a merge's other parent, and Save on blank text.
2. **The bar:** counts, the position, stepping across files and into the Uncommitted mode from a commit, and the close confirmation with Discard and Keep.
3. **Send,** then within three seconds open the editor on a new comment and type. When `?agent`'s edit refreshes the diff:
   - the text, caret and focus stay;
   - the `src/helpers.txt` cards move two lines down;
   - the new-line-3 card goes to the top, Outdated, with its quoted lines;
   - the old-line-3 and `notes/todo.md` cards stay.
4. **Replies:** three seconds later every sent card shows its reply, alternating Addressed and Answered, and the reply notice appears. Send again, and the new comments are numbered after the sent ones.
5. **With notes:** on `?mock&notes&agent`, notes and comments on the same lines of "Edit main" stack with notes first. The split columns stay aligned, and selecting rows below the cards still reports the right lines (`globalThis.heres.lastSelection`).
6. **Errors:** `?mock&reviewError` shows both error notices, and the drafts stay unsent.
7. **Reported state:** `globalThis.heres.lastReview` follows sends, replies and closing. Its `drafts` goes to 1 while a new comment's editor holds text.

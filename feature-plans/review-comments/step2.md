# Step 2 — The page's data

## Goal

The review's logic as a pure module:
- comments from the selection;
- where a comment's lines are now;
- numbering, counts and stepping order;
- replies applied;
- and the bridge payloads.

Also a recorded second state of the working tree, as an agent's edits leave it, and a mock bridge that saves, sends and answers reviews.

## Files affected

- `web/js/review.js` (new): the pure review module. It places comments through `notes.js`' `notesOn`, `notesByPane` and `placeNotes`, which take any item with a note's place fields, so `notes.js` doesn't change.
- `Sources/RepoBuilder/ScriptedRepo.swift`: `edit(_:)`, an agent's edits to the dirty working tree.
- `Sources/make-fixtures/main.swift`: after writing `scripted.json` and `scripted-notes.json`, applies `ScriptedRepo.edit` and records that state's working-tree requests into `scripted-edited.json`; the usage text names it.
- `web/test/fixtures/scripted-edited.json` (generated).
- `web/js/bridge.js`: the mock's `setReview`, `sendReview` and `takeReplies`, `?agent` and `?reviewError`.
- `web/test/review.test.js` (new).
- `web/test/bridge.test.js`: the mock's review requests and `?agent`.

## Change surface

### `review.js`

```js
/** @typedef {{ kind: ' ' | '-' | '+', old: number | null, new: number | null, text: string }} Line */
/** @typedef {{ key: number, number: number | null, commit?: string, uncommitted?: true, base?: string, file: string,
               lines?: { side: 'old' | 'new', start: number, end: number }, diffLines?: Line[], text: string,
               reply: { text: string, addressed: boolean } | null }} Comment */
/** @typedef {{ id: string, comments: Comment[], nextKey: number }} Review */
/** @typedef {{ state: 'inPlace' | 'moved', lines: { side, start, end } } | { state: 'outdated' } | { state: 'file' } | { state: 'unknown' }} Located */
```

- **Numbers:** drafts have `number: null`. Sent comments are numbered 1 to N.
- **`key`:** a page-local identity for cards and stepping, given from `nextKey`.
- **Ids:** they come from an injected `newId`. `main.js` passes `() => crypto.randomUUID().toUpperCase()`, so that they match Swift's uppercase `uuidString`.

```js
export function commentFromSelection(shown, change, file, { positions, column })
// → { fields: { commit? | uncommitted?, base?, file, lines?, diffLines? } } | { refused: string }
export function addRefusal(review, editor)                 // → string | null
export function checkText(text)                            // → string | null
export function addDraft(review, fields, text, newId)      // → Review
export function updateDraft(review, key, text)             // → Review
export function deleteDraft(review, key)                   // → Review | null
export function locateComment(file, comment)               // → Located
export function placeComments(file, comments, rows)        // → { top: [{ comment, located }], under: Map<string, [{ comment, located, side }]> }
export function commentsByPane(comments, changes)          // → notesByPane's shape over comments
export function commentLabel(comment, { placement, kind, located })   // → string
export function reviewCounts(review)                       // → { drafts, sent, addressed, answered }
export function countsText(counts)                         // → string
export function stepOrder(review)                          // → number[] (keys)
export function numberDrafts(review)                       // → { review, sent: number[] }
export function applyReplies(review, batch)                // → { review, applied: number[], unknown: number[], closed: boolean }
export function reviewParams(review)                       // → the bridge's <review>, or null while nothing is sent
export function unsentCount(review, editor)                // → number
```

**`commentFromSelection`:**
- **The place,** from `shown`, as `notes.js` shapes it:
  - a commit gives `{commit}`, refused unless `parent` is the first parent;
  - the Uncommitted mode gives `{uncommitted: true}`;
  - a range gives `{base, commit: head}`, or `{base, uncommitted: true}` to the working tree.
- **The file** is `change.path`.
- **No positions** gives a comment on the file.
- **With positions:**
  - The side is `column` in the split layout. In the unified layout (`column` null) it is `new` when any selected line has a new number, else `old`.
  - `lines` runs from the first to the last of the selected lines' numbers on that side.
  - `diffLines` holds every selected line, as `selectedLines` reports them.
- **Refusal notices:**
  - nothing shown or no change: "Select a file or lines in its diff to comment on them."
  - another parent: "Comments on a merge go on its diff with its first parent."
  - positions in two hunks: "Select lines within one hunk to comment on them."
  - over 400 lines: "Select at most 400 lines to comment on them."

**`addRefusal`:**
- "A review holds at most 100 comments. Close this one to start another." at 100 comments.
- "Finish the comment you're writing first." while the editor holds text.
- null otherwise.

**`checkText`** returns "Write a comment first." for blank text, and "Shorten the comment to 2,000 characters." past 2,000 UTF-16 code units.

**The draft operations:**
- `addDraft` starts a review with a new id when `review` is null.
- `deleteDraft` returns null when the review is left with no comments.

**`locateComment`.** The rule is the decision:
1. A comment without `lines` is `file`. A file whose diff shows no rows is `unknown`: binary, LFS, mode only, empty, or a large diff not yet shown. The caller passes `rows` to `placeComments`.
2. Let Q be the comment's `diffLines` that have a number on its side, in order: their numbers n₁…nₖ and texts q₁…qₖ.
3. **In place:** the file's diff has lines numbered n₁…nₖ on that side, with texts q₁…qₖ.
4. **Moved:** otherwise, take every run of k consecutive lines in one hunk with a number on that side, whose texts are q₁…qₖ. Kinds are ignored. The run whose first number is nearest n₁ wins, the earlier one on a tie. It is `moved`, with that run's numbers as `lines`.
5. **Outdated:** otherwise.

**`placeComments`:**
- Comments that are `inPlace` or `moved` go under rows, through `placeNotes` with their located lines.
- Comments that are `outdated`, `file` or `unknown` go to `top`.
- `rows` false puts every comment at the top as `unknown`.

**`commentsByPane`** is `notesByPane`, and `notesOn` filters comments to the shown place as it does notes.

**`commentLabel`** examples:
- under its lines: "Lines 45–47", "Old line 12";
- at the top: "File", or the original "Lines 40–42" for an outdated or unknown comment;
- in the details pane: "src/util.txt, which has no uncommitted changes · Lines 3–4". The middle part comes from `noteLabel`'s wording for each kind.

**`countsText`** lists the non-zero counts, singular or plural, such as "1 draft · 3 sent · 1 addressed · 1 answered".

**`stepOrder`:** sent comments by number, then drafts by key.

**`numberDrafts`** numbers the drafts after the highest sent number, in key order, and returns the review and the numbers it gave.

**`applyReplies`** sets each named comment's reply, replacing an earlier one:
- `closed` is true when `review` is null or its id isn't the batch's;
- `unknown` lists the numbers the review hasn't sent.

**`reviewParams`** gives the sent comments in the bridge's coded form: `key` and `null` fields left out, `reply` only when set.

**`unsentCount`** is the number of drafts, plus 1 while the editor holds a new comment with non-blank text.

```js
const result = commentFromSelection(shownPlace(), state.diffShown.change, state.diffShown.file, diff.selectedRows());
```

### Recorded edited state

- **`ScriptedRepo.edit(_ repo: RepoBuilder) throws`** (public) changes the work tree that `make` leaves, so that comments on it end up in each place:
  - **`src/helpers.txt`:** two lines inserted at the top. Comments on its changed lines move down two lines.
  - **`src/app/main.txt`:** line 3 (`let sum = a + c`) becomes `let sum = a + b`. A comment on the new line 3 goes outdated, and one on old line 3 stays in place.
  - **`notes/todo.md`:** a line appended. Comments on its first lines stay in place.
- **`make-fixtures`** records `uncommitted`, `uncommittedDiff`, `untrackedDiff` and `blobs` for the edited state, against HEAD and against the range base "Rename util", through `recordUncommitted`. It writes them to `scripted-edited.json`, in `scripted.json`'s format, named `scripted-edited`. `scripted.json` and `scripted-notes.json` don't change.

### Mock bridge

- **`setReview` and `sendReview`** succeed, keeping their params as `globalThis.heres.lastReview` and `globalThis.heres.lastReviewSent`.
- **`?reviewError`** makes both fail with code `reviewFailed` and a fixed message.
- **`takeReplies`** returns the mock's pending replies in arrival order and clears them; without any, it returns `{replies: []}`.
- **`?agent`:** after each successful `sendReview`, with its delay taken as a `createBridge` option `agentDelay` (default 3,000 ms), as `actionDelay` is:
  1. **One delay later,** working-tree requests (`uncommitted`, `uncommittedDiff`, `untrackedDiff`, `blobs`) replay `<set>-edited.json` wherever it recorded the same params, and the mock sends `{type: 'worktree'}` through `globalThis.heres.onEvent`. The recording is looked for in `test/fixtures/` and `dev-fixtures/`, as `?notes` is. A set without one skips this edit.
  2. **One delay after that,** it queues one batch replying to each number in `sent`, and sends `{type: 'replies'}`. Replies alternate between `addressed: true` with "Done: changed as asked." and `addressed: false` with "Left as is: this is intended."

## Verification

Tests first, following the `tdd` skill.

- `swift run make-fixtures` writes `scripted-edited.json`. `git diff --stat` shows `scripted.json` and `scripted-notes.json` unchanged.
- `node --test 'web/test/**/*.test.js'`.

**`review.test.js`:**
- **`commentFromSelection`:**
  - each place, from the fixtures' "Edit main", the Uncommitted mode, and both ranges;
  - the unified side rule with mixed kinds, and the split column rule with a context row selected in the old column;
  - a file comment;
  - each refusal.
- **`locateComment`,** on the recorded pair of states from `scripted.json` and `scripted-edited.json`, through `recordedUncommitted`:
  - the `src/helpers.txt` comments move by two lines;
  - the comment on main.txt's new line 3 goes outdated, and old line 3 stays in place;
  - `notes/todo.md` stays in place.
- **`locateComment`,** on hand-built files:
  - the nearest of two matches, and the earlier on a tie;
  - a match that crosses a hunk boundary is rejected;
  - a binary file is `unknown`.
- **`placeComments`:** a moved card goes under its new last line, and outdated, file and unknown comments go to the top.
- **`commentLabel`:** each example above.
- **The rest:** `numberDrafts` after sent comments; `stepOrder`; `applyReplies` (replacing a reply, unknown numbers, a closed review); `reviewParams` (drafts left out, absent fields left out); `unsentCount` with and without editor text; `checkText` and `addRefusal` at their limits.

**`bridge.test.js`:**
- `setReview` and `sendReview` recorded;
- `?reviewError` failures;
- `takeReplies` empty;
- `?agent` with `agentDelay: 0` and the existing stubbed fetch: the edited replies after the first delay with a `worktree` event, then one batch over the sent numbers with a `replies` event, taken once.

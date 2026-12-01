# Step 2: Line targets in the page

## Goal

A navigation that carries lines selects them in the target file's diff and scrolls to them, so the selection report lists them as if the user had selected them. A notice says when they can't all be shown. Reviewed in mock mode; the app sends lines in step 3.

## Files affected

- `web/js/diff-selection.js`: `targetPositions`; the module doc covers both directions.
- `web/test/diff-selection.test.js`: its tests.
- `web/js/diff-view.js`: `show` takes a line target, selects and scrolls to it, or applies it when the user reveals a large diff.
- `web/js/main.js`: keeps the line target from `takeNavigation` until the target file's diff shows; notices.
- `web/js/bridge.js`: mock navigation reads `lines` and `side`.
- `web/test/bridge.test.js`: mock navigation with lines.

## Change surface

### Bridge contract

`takeNavigation` returns `{ commit, file?, lines?: { side: 'old' | 'new', start, end } }`, with `lines` only alongside `file`. The mock bridge builds it from `?mock&navigate=<hash>&file=<path>&lines=<n>[-<m>][&side=old]`: `side` defaults to `new`, and `lines` is read only with `file`. A malformed `lines` fails `takeNavigation` with a message naming `lines`, which the page shows in its existing notice.

### `targetPositions` (pure, `diff-selection.js`)

```js
/** Finds the shown rows a line target names: the positions of its lines in file order, and whether all, some or none are shown. */
export function targetPositions(file, { side, start, end }) // → { positions: [{ hunk, index }], shown: 'all' | 'some' | 'none' }

const { positions, shown } = targetPositions(state.patch, target.lines);
```

1. A line matches when its number on `side` is between `start` and `end` inclusive: `newLine` for `new`, `oldLine` for `old`. A line without a number on that side never matches (removed lines for `new`, added lines for `old`).
2. Positions are ordered by hunk, then index, like `selectedLines`' input.
3. `shown` is `all` when the matches number `end − start + 1`, `none` when there are none, and `some` otherwise.

### Diff view

`show(change, file, result, target = null)`. When given, `target` is `{ side, positions }` with at least one position, in file order.

| State | Behaviour |
|---|---|
| Rows shown (`text`) | The rows at `positions` are selected as one text selection, from the first to the last; in the split layout, the rows in `side`'s column. Every row in it counts as selected, rows with empty code included. The first row scrolls to the middle of the pane, and into view horizontally. The selection reaches `onSelectLines` as a user's does. In the unified layout it also covers the other side's rows between the first and the last, as a drag would. |
| `large`, not revealed | The gate shows as today. Show diff renders the rows and applies the target. |
| Any other state | The target is ignored. |

- A target applies once. A later render (a layout toggle, another `show`) doesn't apply it again.
- Keyboard focus doesn't move: the log that `navigate()` focuses keeps it, so ↑ and ↓ still move through commits.

### Navigation (`main.js`)

- At its select branch, `navigate()` stores the target's lines as the pending line target `{ commit, file, lines }`, or clears it when the target has none. A missing commit clears it too.
- When `loadChanges` reports that the commit doesn't change the preferred file, the pending target is dropped. The existing notice covers it.
- When `selectFile`'s diff resolves or fails with a pending target, the target is consumed:
  1. Dropped without a notice when the selected commit isn't the target's commit, or when neither the change's `path` nor its `oldPath` is the target's file: the user moved on. A diff error drops it the same way.
  2. For a state other than `text` and `large`, or a diff without hunks: a notice that the file has no text diff to select lines in.
  3. Otherwise `targetPositions` on the shown patch:
     - `none`: a notice that the lines aren't in the diff, which shows changed lines and the lines around them; no target.
     - `some`: the target, and a notice that only some of the lines are in the diff.
     - `all`: the target.
     - For `large`, add a notice that the lines are selected once the diff shows.
- Notices name the lines as `40–58`, or `40`, and say "old lines" for `side: 'old'`.

## Verification

- `node --test web/test/diff-selection.test.js web/test/bridge.test.js`, then `node --test 'web/test/**/*.test.js'`.
- `diff-selection.test.js`, on the file the existing tests build inline:
  - New lines 3–5 give `keep`, `new a` and `new b`, `all`: removed lines between them aren't matched.
  - Old lines 4–5 give `old a` and `old b`, `all`.
  - New lines 5–21 give positions in both hunks, `some`.
  - New lines 8–12 give no positions, `none`.
  - Old line 20 gives `second`, `all`.
  - A file without hunks gives `none`.
  - `selectedLines` on a target's positions lists exactly the target's lines with their numbers.
- `bridge.test.js`: `&lines=3-5` gives `{ side: 'new', start: 3, end: 5 }`. `&side=old` gives old lines. `&lines=7` gives 7–7. A malformed `lines` fails, naming `lines`.
- Mock-mode review with `scripts/dev.sh` in Safari, which shares WebKit with the app. Base URL: `index.html?mock&navigate=bbac34cda7de9fa182df9afd22e4a3bec164763f&file=src/app/main.txt` ("Edit main", hunks at new lines 1–6 and 13–19). After each target, check the report with `heres.lastSelection` in the console.
  - `&lines=2-4`, unified: new lines 2 to 4 are selected, the removed line between included, and centred. The report lists them, and ↑ and ↓ still move through commits.
  - The same in split (toggle, then reload): only the right column.
  - `&lines=3&side=old`: the removed line; in split, in the left column.
  - `&lines=5-14`: lines 5–6 and 13–14 across the hunk header, and the "only some" notice.
  - `&lines=8-10`: nothing selected, and the "not in the diff" notice.
  - `index.html?mock&navigate=45486abc73c936c67f27c5337e4f2fa1736820bb&file=big.txt&lines=3000-3010` ("Large file"): the gate and its notice. Show diff selects lines 3000–3010 and scrolls to them.
  - `index.html?mock&navigate=7442ee09fefd084b467e54cd40f0f9f73351da7a&file=assets/logo.png&lines=1` ("Binary and LFS"): the "no text diff" notice, nothing selected.
  - The base URL without `lines` navigates as before.

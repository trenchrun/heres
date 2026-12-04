# Step 4 — Changes marks on dirty worktrees' HEADs

## Goal

The log and the details pane mark each worktree that has uncommitted changes with a label on its HEAD commit, showing the count, so that worktrees in progress show in the graph.

## Files affected

| File | Change |
|---|---|
| `web/js/labels.js` | `refLabels` takes the changes and adds a `changes` label for each dirty worktree; `changesOf` builds them |
| `web/js/parse.js` | `statusCount`: the number of records in a `status` output |
| `web/js/log-view.js` | `setData` takes the changes; `setChanges` replaces them and redraws the shown rows |
| `web/js/main.js` | Loads `worktrees {full: false}` with the history; feeds the shown worktree's live count |
| `web/css/app.css` | The `changes` label's look, in light and dark |
| `web/test/labels.test.js` | Changes labels |
| `web/test/parse.test.js` | `statusCount` |
| `README.md` | The marks |

## Change surface

### `labels.js`

```js
/** @typedef {{ hash: string, path: string, count: number }} WorktreeChanges */
/** The changes marks from a worktrees reply's overview, the page's own worktree (`root`) counted as `ownCount`. */
export function changesOf(overview, root, ownCount) // → WorktreeChanges[]

export function refLabels(refs, head, marks = NO_MARKS, changes = []) // Label kind gains 'changes'
```

- **`changesOf`:**
  - It takes the entries with a HEAD and a count above 0, in list order. The own worktree's count is `ownCount` in place of the reply's.
  - Prunable and failed entries, and unborn HEADs, are left out.
  - With no overview yet (null), it returns the own worktree's mark alone. Its HEAD is the page's HEAD (`state.head`).
- **`changes` labels:** text is the count, and title is `<n> uncommitted changes in <path>` (`1 uncommitted change in …` for one). They come first on their commit, before the ref labels, so that cut-off labels don't hide them. Several worktrees on one commit get a label each, in list order.

### `parse.js`

```js
/** Counts the records in an uncommitted reply's `status` output, as GitCore counts a worktree's uncommitted paths. */
export function statusCount({ status }) // → number; rejects output not ending with NUL, as parseUncommitted does
```

### `log-view.js`

- `setData({ …, changes = [] })` passes the changes to `refLabels`.
- `setChanges(changes)` recomputes the labels with the data's refs, head and marks, and redraws the shown rows without moving the scroll position or the selection. It does nothing before the first `setData`.
- `labels(hash)` returns the `changes` labels too, so the details pane shows them, through `main.js:931`.

### `main.js`

- `fetchHistory` (`main.js:192`) requests `worktrees {full: false}` beside the refs and the log, while the repo has more than one worktree. While the overview popover holds a full reply from this load, that reply serves the marks instead.
- A failed `worktrees` request doesn't fail the history. The marks then show only the own worktree, and the toolbar notice reads "Other worktrees' changes couldn't be read: <message>".
- The own count is `statusCount` of the latest `uncommitted` reply. Each `loadUncommitted` (`main.js:1053`) calls `log.setChanges(changesOf(…))` when the count or HEAD changed, so the own mark stays live between refreshes.

## Verification

- **`labels.test.js`,** on the recorded `worktrees {full: false}` reply:
  - the dirty linked worktree's label on its HEAD, with its title and singular wording;
  - the own worktree's count replacing the reply's;
  - a clean worktree, the prunable one and an unborn one get none;
  - two dirty worktrees on one commit get two labels in list order, before the ref labels;
  - `changesOf(null, …)` gives the own mark.
- **`parse.test.js`:** `statusCount` on the scripted `uncommitted` reply, on an empty status, and rejecting output without a final NUL.
- **Mock mode:** `scripts/dev.sh`, `index.html?mock` in Safari:
  - the labels on the scripted HEADs, in light and dark;
  - the details pane on such a commit;
  - with `?clean`, the own worktree's label goes and the linked worktree's stays.
- **Commands:** `node --test web/test/labels.test.js`, `node --test web/test/parse.test.js`, `node --test 'web/test/**/*.test.js'`.

## Left to later steps

The marks' context menu (step 5).

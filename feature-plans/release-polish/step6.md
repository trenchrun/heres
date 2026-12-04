# Step 6 — Remove in the overview and the worktree menu

## Goal

A worktree you're done with is removed from the overview instead of copying its command. Rows with a `remove` or `prune` hint get a Remove button, and their context menu gets Remove Worktree…. Both confirm in step 5's sheet and share the page's one-action-at-a-time gate.

## Files affected

| File | Change |
|---|---|
| `web/js/overview.js` | Rows gain `head` and `remove`; `hints` keeps only the unlock command; options take `busy` |
| `web/js/worktrees-view.js` | A row's Remove button with its disabled state and tooltip; `onRemove` |
| `web/js/menus.js` | Remove Worktree… replaces Copy Remove Command and Copy Prune Command; a `remove` menu action |
| `web/js/sync.js` | A busy reason per action; `actionStates` gains `remove` and `cleanUp` |
| `web/js/main.js` | Runs a removal through the gate: busy state, request, notice or error banner, reload |
| `web/js/bridge.js` | Mock `removeWorktree`: `{removed: true}` after the action delay; `?actionError=remove` fails it with git's refusal |
| `web/test/overview.test.js` | Rows from the recorded overview: `remove` states, unlock kept |
| `web/test/menus.test.js` | The worktree menu's Remove item and its states |
| `web/test/sync.test.js` | Busy reasons, and `remove`'s and `cleanUp`'s states |
| `web/test/bridge.test.js` | The mock's `removeWorktree` and its error |
| `README.md` | The overview and context-menu paragraphs, and "What it does"' writes bullet |
| `skills/heres/opening.md` | "What Heres writes" adds Remove, from the worktree overview, which deletes a worktree's folder |

## Change surface

### Overview rows

```js
/** @typedef {{ enabled: boolean, reason: string|null, missing: boolean }} Removal */
// Row gains   head: string|null, remove: Removal|null   and keeps   hints: Hint[]   for the unlock command only
export function overviewRows(overview, root, nowMs, { statuses, locale, timeZone, busy = null } = {})
```

- `remove` is set for a `remove` hint and for a `prune` hint, where `missing: true`. Otherwise it is null.
- It is disabled on the page's own worktree, with "Switch to another worktree to remove this one.", and while an action runs, with `busy` as the reason.
- An `unlock` hint stays a copy hint, "Copy unlock command".

### The overview view

- **A row's Remove button:**
  - Its tooltip reads "Delete this worktree's folder and its record", or "Remove this worktree's record; its folder is gone", or the disabled reason.
  - A click calls `onRemove(row)`.
  - The popover stays open. The rows update with the reload that follows.
- The copy button and its "Copied" status stay for unlock.

### The worktree menu

```js
// MenuAction gains   { kind: 'remove', path: string, head: string|null, agentSession: boolean }
export function worktreeMenu({ path, branch, prunable, head }, { root, baseName, count, hints, agentSession = false, busy = null })
```

- After the separator, an overview row's `remove` or `prune` hint gives "Remove Worktree…". It is disabled on the page's own worktree and while an action runs.
- An `unlock` hint keeps "Copy Unlock Command".
- Labels, marks and log rows get no Remove item: hints come only from an overview row, as today.

### The gate and the run

- **`sync.js`:**
  - Each action has its own busy reason: "A fetch is running.", "A pull is running.", "A download is running.", "A worktree is being removed." and "A cleanup is running.".
  - `actionStates` returns `remove: { enabled, reason }` and `cleanUp: { enabled, reason }`, each gated only by a running action. Step 8's overlay uses `cleanUp`.
- **`main.js`'s removal,** from the button or the menu action:
  1. When `remove` isn't enabled, it shows the reason as a notice.
  2. Otherwise it marks `remove` as running (Fetch, Pull and Download disable), then requests `removeWorktree` with the row's path, HEAD and whether `statuses` has a session for it.
  3. `removed: true` shows "Removed the worktree <folder name>." `removed: false` (Cancel) shows nothing.
  4. A failure shows git's message in the error banner, as the other actions' failures do.
  5. Either way it clears the running state and reloads the history and, when it's open, the overview.

## Verification

- `node --test web/test/overview.test.js web/test/menus.test.js web/test/sync.test.js web/test/bridge.test.js`:
  - **Overview rows:**
    - the recorded `squashed` row has an enabled `remove`;
    - the `stale` row has `missing: true`;
    - the locked `x` row keeps its unlock copy hint and has no `remove`;
    - with `root` set to `squashed`, its `remove` is disabled with the reason;
    - with `busy`, every `remove` is disabled with it.
  - **Menus:** Remove Worktree… replaces the copy items with the `remove` action; disabled on the root and while busy; unlock unchanged.
  - **Sync:** each action's busy reason; `remove` and `cleanUp` are enabled when idle and disabled with the reason while any action runs.
  - **Mock:** `removeWorktree` resolves to `removed: true`; with `?actionError=remove` it fails with git's message.
- Mock-mode review:
  - `?mock` overview: Remove on `squashed` and `stale`, Copy on `x`. Clicking Remove shows "Fetch" disabled with the busy reason, then the success notice.
  - `?mock&actionError=remove`: the banner.
  - A row's context menu needs the app, so it's checked in the launch.
- A launch, asked first, of `build/Heres.app` on a scratch repo with these linked worktrees:
  - a merged clean one with a git-ignored file;
  - a merged one with an open Claude Code session;
  - a locked one;
  - one whose folder was deleted.

  Check:
  - the sheet's text in each case, the session line included;
  - Cancel leaves the worktree;
  - Remove deletes the folder and the row disappears;
  - a hidden page of the removed worktree closes;
  - the shown worktree's own row is disabled;
  - Remove Worktree… in the row's context menu does the same.

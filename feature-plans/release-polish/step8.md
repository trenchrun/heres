# Step 8 — The Clean Up overlay

## Goal

A Clean Up… button in the footer and Repository › Clean Up… open an overlay. It lists every cleanup with a checkbox: safe items ticked, a "Check first" section unticked. One click runs the ticked ones and shows each item's result.

## Files affected

| File | Change |
|---|---|
| `web/index.html` | The footer's Clean Up… button after Pull; a `<dialog id="cleanup">` |
| `web/css/app.css` | The dialog, its sections, rows, checkboxes, disabled rows and results |
| `web/js/cleanup.js` | New pure module: sections and default ticks, the worktree tie, the request, the results |
| `web/js/cleanup-view.js` | New view: the dialog's states |
| `web/js/main.js` | Opens the overlay from the button and the `cleanUp` command, loads candidates, runs `cleanUp` through the gate, reloads |
| `web/js/bridge.js` | Mock `cleanUp`: every item succeeds after the action delay; `?actionError=cleanUp` fails the first item with git's refusal. A new `?sessions=squashed` case adds a working session in `/fixtures/squashed` to the `working` case's sessions |
| `web/test/cleanup.test.js` | New: the module's tests on the recorded candidates |
| `web/test/bridge.test.js` | The mock's `cleanUp` with and without the error; the `squashed` sessions case, and the invalid-case message that now lists it |
| `Sources/Heres/MainMenu.swift` | Repository › Clean Up… after Pull, no shortcut |
| `Sources/Heres/RepoWindowController.swift` | `cleanUp(_:)` sends the shown page the command |
| `Sources/Heres/Bridge.swift` | Event `.cleanUp` → `{ type: "command", name: "cleanUp" }` |
| `README.md` | A Clean Up paragraph after the overview's; "What it does"' writes bullet; the overview paragraph's "Its branch stays" points to Clean Up |
| `skills/heres/opening.md` | "What Heres writes" adds Clean Up, from its footer or menu, which removes worktrees and deletes local branches |

## Change surface

### `cleanup.js`

```js
/** @typedef {{ id: string, kind: 'worktree'|'branch', section: 'worktrees'|'branches'|'check', title: string, detail: string,
               ticked: boolean, enabled: boolean, reason: string|null, tiedTo: string|null, target: object }} CleanupItem */

/** The overlay's header, note and items from the `cleanupCandidates` reply; `root` is the page's worktree, `statuses` from `worktreeStatuses`. */
export function cleanupItems(candidates, root, { statuses = new Map() } = {}) // → { header, note, items }

/** The items after the user ticks or unticks one. */
export function toggleItem(items, id, ticked) // → items

/** The `cleanUp` request for the ticked, enabled items. */
export function cleanupRequest(items) // → { worktrees: [{ path, head }], branches: [{ name, tip }] }

/** Each item's result line and the footer's summary, from the `cleanUp` reply. */
export function cleanupResults(items, reply) // → { lines: Map<id, { done, text }>, summary, failure }
```

Example call site:

```js
const reply = await bridge.request('cleanUp', cleanupRequest(state.cleanup.items));
```

**Rules (the decision):**

1. **Sections:**
   - **Worktrees,** ticked: candidate worktrees without a session in `statuses`.
   - **Branches,** ticked: merged branches that aren't tied to a worktree, or are tied to one in Worktrees.
   - **Check first,** unticked:
     - candidate worktrees with a session, with the detail "A Claude Code session is open in it";
     - branches tied to those worktrees;
     - every `upstreamGone` branch.
2. **Text:**
   - The title is the worktree's folder name, or the branch's short name.
   - A worktree's detail is its branch or "detached", then "All its commits are in <base>", "Its changes are in <base> (<short hash>)" or "Folder missing".
   - A branch's detail is its short tip and its reason. A tied branch adds "Checked out in <folder>: removed with it". A gone branch reads "Upstream <short upstream> is gone · <n> commits not in <base>", or without a count, "Upstream <short upstream> is gone".
3. **The shown worktree,** the one whose path is `root`, and branches tied to it, are disabled and unticked, with the reason "Shown in this window: switch to another worktree to remove it".
4. **The tie:**
   - Unticking a worktree unticks and disables its tied branches, with the reason "Removed only with <folder>".
   - Ticking it again enables them and restores their section's default tick.
5. **Header and note:**
   - The header is "Compared with <base>", or the overview's no-base text.
   - The note, when `unchecked > 0`, is "<n> older branches weren't checked for squash merges."
6. **Results:**
   - A removed worktree reads "Removed". A deleted branch reads "Deleted (was <short tip>)". A failed item shows its error.
   - The summary is "Removed <n> worktree(s) and deleted <m> branch(es).", with the zero parts left out. Failures add " <k> failed." and set `failure`.

### The view's states

`createCleanupView(dialog, { onToggle, onCleanUp, onRetry, onClose })` returns `show(state)`. `state` is one of:

- **loading:** "Reading what can be cleaned up…".
- **failure:** the error message and Retry.
- **empty:** "Nothing to clean up." and Close.
- **list:**
  - The header, the note, and the three sections; an empty section is hidden.
  - Each row has its checkbox, title, detail, and the disabled reason as tooltip.
  - The primary button reads "Clean Up <n> Items", or "Clean Up" disabled at 0. It is also disabled with the gate's reason while another action runs.
  - Cancel closes.
- **running:** checkboxes and buttons disabled, and the primary button reads "Cleaning Up…".
- **results:** each row's result line, ticked rows only, and Close.

The dialog opens with `showModal()`. Escape closes it except while running.

### Page

- **Opening.** The footer button and the `cleanUp` command open the overlay in its loading state, then request `cleanupCandidates`. The page reads the agent statuses it already holds for `statuses`.
- **Running.** "Clean Up" goes through `actionStates().cleanUp`:
  1. It marks `cleanUp` as running and requests `cleanUp`.
  2. It shows the results.
  3. It shows the summary as a footer notice, a failure notice when any item failed.
  4. It reloads the history and, when open, the overview.
  - A failure of the whole request shows in the overlay's failure state.
- **Footer button.** Disabled with the gate's reason while an action runs, and hidden until the refs have loaded, like Fetch and Pull.

### Menu

- Repository › Clean Up… sends the shown page `{ type: "command", name: "cleanUp" }`.
- The page treats it as the button: while another action runs, it shows the gate's reason as a notice.

## Verification

- `node --test web/test/cleanup.test.js web/test/bridge.test.js`, on the recorded candidates:
  - **Default sections:** `squashed` and `stale` in Worktrees; merged branches in Branches with `squashed` tied; `abandoned` in Check first, unticked, with "1 commit not in origin/main".
  - **Statuses:** a session for `squashed` moves it and its branch to Check first, unticked.
  - **`root`:** `root` set to `squashed` disables both, with the reason.
  - **Tie:** unticking `squashed` unticks and disables its branch; ticking it restores the branch's tick.
  - **Request:** `cleanupRequest` holds only ticked, enabled items, worktrees with HEADs and branches with tips.
  - **Results:** each item's line, the summary with and without failures, and zero parts left out.
  - **Note and header:** the note with `unchecked`; the no-base header.
  - **Mock:**
    - `cleanUp` succeeds every item, and with `?actionError=cleanUp` the first item fails;
    - `?sessions=squashed` adds the session in `/fixtures/squashed`.
- `swift test` passes; the menu item and the event have no unit tests.
- Mock-mode review:
  - `?mock`: open from the footer, review the sections, tick and untick (the tie), run, and see the results and the footer summary.
  - `?mock&actionError=cleanUp`: a failed row and the red summary.
  - `?mock&sessions=squashed`: `squashed` and its branch under Check first, unticked.
  - The empty state, with every item unticked to check the disabled button.
  - Light and dark appearance.
- A launch, asked first, of `build/Heres.app` on a scratch repo with a local remote:
  - branches merged by a merge and by a squash;
  - a branch whose remote branch was deleted, with an unmerged commit;
  - a merged clean worktree;
  - a worktree whose folder was deleted.

  Check:
  - Repository › Clean Up… opens the overlay;
  - the defaults, ticked and unticked as listed;
  - running leaves the unticked gone-upstream branch;
  - the results list the deleted branches' tips;
  - `git branch` and `git worktree list` agree with the results.

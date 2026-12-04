# Step 3 — The overview popover

## Goal

The toolbar's worktree switcher becomes a button that opens the overview: a row per worktree with its numbers, notes and hints. A row switches the window to its worktree. Review switches and opens the worktree's work since the base. Copy copies a hint's command.

## Files affected

| File | Change |
|---|---|
| `web/index.html` | The `#worktree` `<select>` becomes a button and an empty popover container |
| `web/css/app.css` | The button, the popover and its rows |
| `web/js/overview.js` (new) | Pure: the popover's header and rows from the `worktrees` reply |
| `web/js/worktrees-view.js` (new) | The popover view |
| `web/js/main.js` | The button's label and visibility, loading the overview, its actions |
| `web/js/bridge.js` | Mock: `?worktreesError` fails `worktrees`; `showWorktree` with `open` succeeds |
| `web/test/overview.test.js` (new) | Rows from the recorded overview |
| `Sources/GitCore/BridgeRequest.swift` | `showWorktree {path, open?}` and `WorktreeOpen` |
| `Sources/Heres/Bridge.swift`, `Sources/Heres/WorktreePage.swift` | The `showWorktree` closure carries `open` |
| `Sources/Heres/RepoWindowController.swift` | `showWorktree(at:open:)` reads the work's base before switching, then navigates the shown page |
| `Tests/GitCoreTests/BridgeRequestTests.swift` | `open` decoding |
| `README.md` | The overview, replacing the switcher's description |

## Change surface

### Bridge

```swift
public enum WorktreeOpen: String, Sendable { case work, uncommitted }
case showWorktree(path: String, open: WorktreeOpen?)
```

- `open` is optional: `"work"` or `"uncommitted"`. Any other value is an `invalidRequest` naming `open`. `path` is checked as it is today (`BridgeRequest.swift:64`).
- **`RepoWindowController.showWorktree(at:open:)`:**
  1. Check the path is listed, and find or open the target's client, as `showWorktree(at:)` does today (`RepoWindowController.swift:204`).
  2. With `.work`, read `client.workBase()` on the target's client before switching. A thrown error replies with the failure, and the window stays as it was.
  3. `show(client)`.
  4. With `.work`, `page.navigate(to: OpenTarget(folder: root, commit: nil, uncommitted: true, base: workBase))`. With `.uncommitted`, `OpenTarget(folder: root, commit: nil, uncommitted: true)`.
  - A new page takes the target with `takeNavigation` at start, as pages opened from the CLI do.

### Pure module: `overview.js`

```js
/** The popover's header and rows from the worktrees reply's overview; `root` is the page's worktree, `nowMs` the time for dates. */
export function overviewRows(overview, root, nowMs) // → { header: string, rows: Row[] }
```

`Row`:
- `path`, `title` (folder name, as `worktreeOptions` names it), `branch` (short name, `detached`, or `no commits yet` for an unborn HEAD);
- `current`, `switchable` (live and not current), `reviewable` (has a merge base);
- `stats`: for example `↑3 ↓2 · 30 files · clean · Today 14:02`, or `3 uncommitted` in place of `clean`; without a comparison, only uncommitted and activity;
- `description`;
- `notes`, in this order:
  - merged: "Its changes are in origin/main (0d77485f)", or "All its commits are in origin/main";
  - "Upstream gone";
  - "Locked: <reason>" or "Locked";
  - "Folder missing";
  - one note per overlap: "Shares README.md, CLAUDE.md with mcp-server", naming the first 5 paths and "and N more";
- `hints`: `{label: 'Copy remove command' | 'Copy unlock command' | 'Copy prune command', command}`;
- `error`.

**The header:**
- "Compared with origin/main";
- "No base branch: origin/HEAD, main and master don't exist".

### View: `worktrees-view.js`

- **Inputs:**
  - the anchor button;
  - callbacks `onOpen()`, `onSwitch(path)`, `onReview(path)`, `onCopy(command)`, `onRetry()`;
  - `show({header, rows})`, `showLoading()`, `showError(message)`.
- **States:**
  - **Closed.**
  - **Loading:** the first open, with no rows yet. It says "Loading worktrees…".
  - **Rows:**
    - The current row is marked.
    - A non-switchable row's main action is inactive: the current row closes the popover, and a prunable row does nothing.
    - Each row shows Review only when `reviewable`, and one Copy button per hint. A row's error shows in place of its stats.
  - **Failed:** the message and Retry. A later load replaces it.
  - A refresh while open keeps the shown rows until the new reply replaces them.
- **Behaviour:**
  - It's an HTML popover anchored below the button.
  - Esc and a click outside close it, returning focus to the button.
  - Rows and their buttons are in tab order.
  - A switch or Review that succeeds closes it. One that fails keeps it open, and the toolbar notice shows the message.

### Page: `main.js`

- **The button:**
  - Its label and visibility come from `worktreeOptions` (`labels.js:23`), as the `<select>`'s did. Its title is the worktree's path.
  - It loads `worktrees {full: true}` when the popover opens, and again on each `refresh` event while it's open.
  - A failed request shows the view's failed state.
- **Actions:**
  - Switch: `showWorktree {path}`.
  - Review: `showWorktree {path, open: 'work'}`. Its failure notice reads "The worktree's work couldn't be opened: <message>".
  - Copy: `copyText`.
  - `switchWorktree`'s `<select>` handling (`main.js:826`) goes.

## Verification

- **`overview.test.js`,** on the recorded `worktrees` replies in `scripted.json`:
  - the header with and without a base;
  - the current row;
  - the merged-by-content row's note and remove hint;
  - the locked row's note;
  - the prunable row (not switchable, prune hint);
  - overlap notes naming each other, including the "and N more" cut, on a reply edited in the test;
  - the dirty row's stats;
  - the unborn and error rows, on edited replies.
- **`BridgeRequestTests`:** `showWorktree` with no `open`, `work`, `uncommitted`, and an unknown value.
- **Mock mode:** `scripts/dev.sh`, then `index.html?mock` in Safari:
  - open the popover;
  - check each row of the scripted fixture;
  - check that Copy gives the feedback the details pane's Copy button gives (`details-view.js:87`);
  - check that Esc and a click outside close the popover;
  - check `?worktreesError` (failed state and Retry) and `?worktreeError` (the switch failure notice).
- **Launch** (asked first): a scratch repo with a linked worktree that has commits and uncommitted changes, and one squash-merged.
  - Review opens the working-tree range from the merge base in the other worktree's page, and the switcher's label follows.
  - Review on a worktree of a repo without a base leaves the window as it was, with the notice.
- **Commands:** `node --test web/test/overview.test.js`, `node --test 'web/test/**/*.test.js'`, `swift test --filter BridgeRequestTests`, `scripts/build.sh`.

## Left to later steps

The changes marks (step 4). The worktree menu and the rows' context menu (step 5).

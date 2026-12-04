# Release polish — plan summary

## Goal

Fixes before the public release:
- Heres is described as a Git client, not a viewer.
- The log's columns resize one by one.
- A status footer takes the notice and the repository actions off the crowded toolbar.
- Opening a repository fetches.
- Worktrees and branches you're done with are removed from the app: a Remove button in the worktree overview, and a Clean Up overlay that lists every cleanup at once.

## Scope

- **Wording.**
  - Every place that describes the product calls Heres "a Git client for macOS" (short form "Git client"), not a history viewer. That covers the README tagline, the About panel, `CLAUDE.md`'s opening, both skills, the hook's introductions, the MCP server's instructions and the `public-release` plan's repo and formula descriptions.
  - Statements that read *requests* are read-only stay. They describe the boundary, not the product.
- **Log columns.**
  - The borders between Subject, Author, Date and Hash in the log's header can be dragged.
  - Dragging a border moves width between the two columns beside it. Each column keeps a minimum width.
  - Double-clicking a border restores the default widths, which are today's.
  - The widths are global preferences, kept across windows and launches.
  - When the log is too narrow for them, Author, Date and Hash shrink in proportion. The stored widths stay, so widening the log brings them back.
- **Footer.**
  - A status bar at the window's bottom holds the notice on the left. On the right it holds the tracking indicator, Fetch and Pull, and Clean Up (once step 8 lands).
  - The action error banner moves from under the toolbar to just above the footer.
  - Notices that report a failure are red. Every other notice (results, refusals, "nothing to show") uses the dimmed text colour. A notice too long for the footer shows in full in its tooltip.
  - The toolbar keeps the worktree button, the agent status, the branches menu, the range, Follow HEAD, Uncommitted, Agents and the search field.
- **Fetch on open.**
  - When a repository's window opens, however it was opened, its first page runs Fetch once its history has loaded, when the repository has a remote.
  - Switching worktrees, refreshes, focus and FSEvents never fetch.
  - A failed automatic fetch shows as an error notice, not the error banner. One that changes nothing shows no notice. One that changes refs shows Fetch's usual notice.
- **Remove.**
  - In the overview, a row whose hint is `remove` (merged, clean, unlocked) or `prune` (folder missing, unlocked) gets a Remove button in place of the copy button. The overview row's context menu gets Remove Worktree… in place of Copy Remove Command and Copy Prune Command.
  - Unlock keeps its copy button and menu item, since a lock is set on purpose.
  - Remove first shows a native sheet naming the worktree. It says that the folder is deleted, git-ignored files included, and that a Claude Code session is open in the worktree when the page knows of one. A folder-missing worktree's sheet says only its record is removed.
  - Remove runs `git worktree remove` on that worktree.
  - The shown worktree can't be removed from its own page. Its Remove is disabled, with the reason as its tooltip.
  - `heres worktrees` and `read_worktrees` keep their hints, for agents to run.
- **Clean Up.**
  - A Clean Up… button in the footer and Repository › Clean Up… (no shortcut) open an overlay listing every cleanup, each with a checkbox.
  - **Ticked by default:**
    - linked worktrees that are merged into the base, clean and unlocked;
    - worktrees whose folder is gone and that aren't locked;
    - local branches merged into the base, by ancestry or by content (squash), that no remaining worktree has checked out.
  - **Check first, unticked:**
    - local branches whose upstream is gone, that aren't merged and that no worktree has checked out. The row says how many of their commits aren't in the base;
    - ticked-by-default worktrees with an open Claude Code session, and their branches.
  - **Never listed:**
    - the main worktree;
    - `main`, `master` and the base's own local branch;
    - branches whose upstream is the base;
    - branches checked out in a worktree that stays;
    - locked or dirty worktrees.
  - A branch checked out in a listed worktree is removed only with it. Unticking the worktree unticks and disables the branch.
  - The shown worktree, and a branch tied to it, show disabled, with the reason.
  - Clean Up runs the ticked worktree removals, then the ticked branch deletions, one at a time. A failure doesn't stop the rest.
  - The overlay then shows each item's result. A deleted branch shows its tip (`Deleted feature/x (was a1b2c3d)`), so it can be recreated. The footer sums up the run.
  - The base is detected as the worktree overview detects it. Without a base, the overlay lists only folder-missing worktrees and gone-upstream branches, and says why.
- **One action at a time.** Fetch, Pull, Download, Remove and Clean Up share the page's busy gate: while one runs, the others are disabled with the reason.
- **Docs.** README, `CLAUDE.md`, the `tdd` skill and the `heres` skill's "What Heres writes" name the new writes and Fetch on open. Approving this plan approves the `CLAUDE.md` edits its steps list.

## Out of scope

- Removing dirty or locked worktrees (`--force`), unlocking from the app, and removing a worktree's branch from the Remove button: Clean Up deletes branches.
- Remote branches: deleting them on the remote, or pruning remote-tracking refs (Fetch already prunes).
- Stashes, tags, `git gc` and `git maintenance`.
- Cleanup from the CLI or MCP: agents run the hints.
- A setting to turn Fetch on open off, and fetching on a timer.
- Resizing the details/files split or the side-by-side diff's columns. Hiding or reordering log columns.
- Showing which ignored files a removal deletes.

## Approach

1. **Footer and columns are page-only.** A new pure module computes column widths from the stored ones, the available width and a drag. The log view applies them to its header and rows through one CSS grid template. The footer is markup and CSS. `main.js` sets every notice through one function that takes the text and whether it reports a failure.
2. **Fetch on open:** `WorktreePage` is created with a flag that's true only for the page a window is created with. A new take-once bridge request `takeAutoFetch` returns the flag and clears it. After its first load, the page runs its usual Fetch with the automatic variant's notices.
3. **Writes:** GitCore gains two writing builders, both run in the repository's common dir, as the hints' `git -C '<common dir>'` runs. Each target carries what the page showed, and GitCore checks it again just before writing:
   - `worktree remove --end-of-options <path>`. The worktree must still be listed with the same HEAD, linked, unlocked, and not the client's own worktree.
   - `branch -D --end-of-options <name>`. `refs/heads/<name>` must still point at the shown tip.
   - git refuses on its own a dirty worktree, a locked one, one with submodules, and a branch checked out in any worktree.
   - Both were checked on Apple git 2.39.5:
     - From the common dir, `worktree remove` deleted a clean worktree's folder, an ignored file in it included, and removed a folder-missing worktree's record.
     - `branch -D` refused a branch checked out in another worktree.
4. **Cleanup candidates** come from GitCore, as the overview does:
   - The worktrees are the full overview's entries with a `remove` or `prune` hint.
   - The branches come from two reads:
     - `for-each-ref --format=%(refname)%00%(objectname)%00%(upstream)%00%(upstream:track,nobracket)%00%(committerdate:unix) refs/heads` gives every branch's tip, upstream, gone state and date;
     - `for-each-ref --merged=<base commit> --format=%(refname) refs/heads` gives the ancestors of the base.
   - The others get the overview's merged-by-content check, 4 at a time, at most 100 of them, most recently committed first. The reply counts the ones it skipped.
   - A gone upstream's unmerged commits come from `rev-list --count <base>..<tip>`.
   - Whether a session is open is the page's knowledge, from the agent statuses it already reads. The pure cleanup module turns candidates and statuses into the overlay's sections and ticks, and the ticks into the request.
5. **Bridge.** One example call site per request in the steps.
   - `takeAutoFetch` → `{fetch}`;
   - `cleanupCandidates` → `{candidates}`;
   - `removeWorktree {path, head, agentSession}` → `{removed}`. Swift shows the confirmation sheet and runs the removal. Cancel replies `removed: false`;
   - `cleanUp {worktrees: [{path, head}], branches: [{name, tip}]}` → per-item results;
   - a `cleanUp` command event from the Repository menu.
   - After a removal, the page asks the window to re-read its worktrees, which closes hidden pages of removed worktrees as today.
6. **Mock mode.** Mock mode answers the new requests from the recorded candidates with a delayed success. `?actionError=remove|cleanUp` fails them: Remove with git's refusal, and Clean Up with one item's failure. `?autoFetch` makes the first page fetch on open.

## Dependencies

None new. Swift 6.1.2 (tools 6.0, Swift 6 language mode), Node 24, macOS 14 and git ≥ 2.36 at runtime are all unchanged. Every flag used exists in 2.36: `worktree remove` on a missing folder since 2.18, and `--end-of-options` since 2.24. The overlay is an HTML `<dialog>` opened with `showModal()`, which macOS 14's WebKit supports.

## Open questions and defaults

| Question | Default, and why | What would change it |
|---|---|---|
| A setting for Fetch on open | None. A failure is one notice in the footer, and a fetch only writes remote-tracking refs, tags and objects | Users offline or behind a VPN finding the notice noisy: a toggle in Settings |
| Content check for many branches | The 100 most recently committed unmerged branches, 4 at a time. The overlay says how many weren't checked | Repos with many stale branches wanting all checked: batch them |
| Removing the shown worktree | Not from its own page: removal would leave the page on a deleted folder, and its result would land on a hidden page | Wanting it: the window switches to the main worktree first, and the result is queued for the page it shows |
| Race between the check and `branch -D` | GitCore re-reads the tip right before deleting. `update-ref -d <ref> <old>` would be atomic, but it skips git's checked-out check and leaves the branch's config | — |
| Column widths' scope | Global: author names and date formats don't depend on the repository, and a new window opens with your widths | Wanting widths per window, like the pane splits |
| Agent status turned off | The page can't tell a session is open, so such worktrees count as safe and are ticked | — |

## Risk and rollback

- **Blast radius:**
  - The page's layout: toolbar, footer, log header.
  - Every notice's colour.
  - A fetch on each window open.
  - Two new writes, reached from the overview, its context menu, the footer and the Repository menu.
  - A new global preference key, `logColumns`.
  - The scripted repo gains a branch, which changes the recorded `refs`, log and overview replies.
- **What Heres changes:**
  - Read requests stay read-only and keep their tests.
  - Remove deletes a worktree's folder, git-ignored files included (`.env`, build output). Those can't be recovered, hence the sheet.
  - Clean Up's ticked-by-default items lose no commits and no uncommitted work. A deleted branch's tip is shown so it can be recreated, and its commits stay in the base (ancestry) or have their content there (squash). A "Check first" branch's unmerged commits become unreachable once deleted. Only HEAD's reflog may still hold them.
  - Each write checks again that its target is what the page showed (HEAD, tip, listed, unlocked, not shown). git refuses dirty or locked worktrees and checked-out branches.
  - Fetch on open writes what a manual Fetch writes, `--prune` included, on every window open.
- **What could break:**
  - Opening a repository shows "Fetching…" and may trigger a one-time Keychain prompt.
  - Tests that read the scripted repo's refs update their expectations to the new branch, without weakening.
  - Older builds ignore `logColumns`.
- **Rollback:** revert the steps' commits. `logColumns` becomes an unused key. Removed worktrees and deleted branches stay removed: recreate a branch from the tip its result showed.

## Step index

Expected size: about 2,800 lines including tests. That's a high workload, comparable to `worktree-overview`.

| # | Step | Depends on | Verified by |
|---|---|---|---|
| 1 | Wording: "a Git client for macOS" in the README, About panel, `CLAUDE.md`, skills, hook, MCP instructions and the `public-release` plan | — | `swift test --filter HookTests`, `MCPToolsTests` and `SkillTests` with updated strings; `git grep -i viewer` shows only `CFBundleTypeRole` |
| 2 | Resizable log columns: the pure widths module, the header's handles, `logColumns` in global prefs | — | `node --test web/test/log-columns.test.js`; mock-mode review (drag, minimums, narrow window, reset, reload) |
| 3 | The footer: notice, tracking, Fetch and Pull at the bottom, the error banner above it, failure and info notices | — | mock-mode review (`?mock`, `?mock&actionError=fetch`, `?mock&aheadBehind=1,3`, a long notice); `node --test` still passes |
| 4 | Fetch on open: the first page's flag, `takeAutoFetch`, the automatic Fetch's notices, docs | 3 | `swift test --filter BridgeRequestTests`; `node --test web/test/sync.test.js web/test/bridge.test.js`; mock-mode review with `?autoFetch`; a launch, asked first |
| 5 | Removing worktrees and deleting branches: the `worktree remove` and `branch -D` builders, GitCore's `removeWorktree`, `deleteBranch` and `cleanUp` with their checks and per-item results, the `removeWorktree` (with its sheet) and `cleanUp` bridge requests, the window's worktree re-read, the boundary rule | — | `swift test --filter GitCommandTests` (builders, which write); `swift test --filter WorktreeCleanupTests` (each check and refusal, ignored files, missing folder, order, per-item failures, on temporary repos); `swift test --filter BridgeRequestTests` |
| 6 | Remove in the overview and the worktree menu: rows' Remove, Remove Worktree…, the busy gate with `remove` and `cleanUp`, mock, docs | 3, 5 | `node --test` (overview rows, menus, action states, mock); mock-mode review; a launch, asked first, removing a scratch repo's worktrees (the sheet's cases) |
| 7 | GitCore cleanup candidates: branches merged or with a gone upstream, the content check's cap, the `cleanupCandidates` request, the scripted branch and fixtures | — | `swift test --filter CleanupCandidatesTests` and `BridgeRequestTests`; `swift run make-fixtures`; `node --test` with updated expectations |
| 8 | The Clean Up overlay: footer button, Repository › Clean Up…, the pure cleanup module, the view's states, mock, README | 3, 5, 6, 7 | `node --test web/test/cleanup.test.js web/test/bridge.test.js`; `swift test`; mock-mode review of each state; a launch, asked first, cleaning up a scratch repo |

# Step 2 — The switcher

## Goal

A footer button names the checked-out branch and opens a popover. It lists the local and remote branches with their ↑/↓, a filter and keyboard navigation. Picking a row switches to it, checks out a remote branch, runs Switch and Pull, or shows the worktree that has the branch checked out. Switching shares the one-action-at-a-time gate, and its outcome reaches the footer as a notice and, for git's messages, the error banner.

## Files affected

- `web/js/parse.js`: `parseTracks`.
- `web/js/branches.js` (new, pure): the popover's rows, the filter, remote-to-local names, Switch and Pull's availability, the switch notices.
- `web/js/branches-view.js` (new): the footer button and the popover.
- `web/js/sync.js`: the `checkout` busy reason and action state; exports Pull's blocker for Switch and Pull.
- `web/js/main.js`: loads `tracks` while the popover is open, runs `switchBranch` through the action gate, and shows its notice after the reload.
- `web/js/bridge.js`: the mock bridge answers `tracks`, `switchBranch` and `createBranch`.
- `web/index.html`: the footer's branch button and the popover element.
- `web/css/app.css`: the button, the popover and its rows.
- `web/test/parse.test.js`, `web/test/branches.test.js` (new), `web/test/sync.test.js`, `web/test/bridge.test.js`.
- `Sources/RepoBuilder/ScriptedRepo.swift`:
  - `b` tracks `origin/b`, a new remote ref at the "Octopus merge" commit, so `b` is behind and not ahead;
  - a new remote-only `refs/remotes/origin/remote-only` at `refs/remotes/origin/main~1`.
  - Both point at existing commits, so recorded hashes stay.
- `Sources/make-fixtures/main.swift`: records `tracks`.
- `web/test/fixtures/*.json`: regenerated. Tests that read the recorded refs, cleanup candidates or overview update their expectations to the new branches without weakening them.

## Change surface

### Parsing

```js
/** Reads `tracks`' output: each branch's commits ahead of and behind its upstream, or gone. */
export function parseTracks({ tracks }) // → Map<ref, { ahead: number, behind: number, gone: boolean }>
```

- An empty track means 0 and 0.
- Any track other than `ahead N`, `behind N`, `ahead N, behind M`, `gone` or empty throws, naming the expected forms.

### `branches.js`

```js
/** @typedef {{ branch: string, tip: string } | { remote: string, tip: string } | { create: string, start: string }} SwitchTarget */
/** @typedef {{ kind: 'switch', target: SwitchTarget, pull: boolean } | { kind: 'showWorktree', path: string }} BranchAction */
/** @typedef {{ kind: 'local', ref: string, name: string, current: boolean, upstream: string|null, ahead: number|null, behind: number|null,
               gone: boolean, worktreePath: string|null, action: BranchAction|null, pull: { label: string, action: BranchAction }|null,
               reason: string|null } |
              { kind: 'remote', ref: string, name: string, localName: string|null, action: BranchAction|null, reason: string|null }} BranchRow */

/** The popover's local and remote rows, and each row's action, or the reason it has none. */
export function branchRows({ refs, head, upstreams, tracks, remotes, worktrees, root, busy }) // → { local: BranchRow[], remote: BranchRow[] }
/** The rows whose name contains the query, case ignored. */
export function filterRows(rows, query)
/** A remote branch's local name: the ref without `refs/remotes/<remote>/` for the longest remote that prefixes it, or null. */
export function localNameOf(remoteRef, remotes)
/** The notice and banner text for a switch's reply. */
export function switchNotice({ target, reply, before, after, carried }) // → { text, failure, banner: string|null }

const { local, remote } = branchRows({ ...state.refs, upstreams: state.upstreams, tracks, remotes: state.remotes, worktrees: state.worktrees, root: state.root, busy });
```

- **Local rows:**
  - the checked-out branch first, marked `current`, with no action;
  - then the rest, ordered case-insensitively by name;
  - a branch checked out in another worktree gets `worktreePath`, and the action `showWorktree`;
  - the others get `switch` to `{branch, tip}`;
  - `ahead` and `behind` are null until `tracks` loads.
- **Switch and Pull** (`pull`): a row with an upstream that exists among the refs, and that sync.js's Pull blocker doesn't block, given the row's counts.
  - Its label is `Switch and Pull ↓N` when behind, else `Switch and Pull`.
  - None while the counts are unknown.
- **Remote rows:** the remote branches no local branch tracks, ordered the same way.
  - The action is `switch` to `{remote, tip}`.
  - A row is disabled with the reason when `localNameOf` finds no remote, or when its local name is taken: "A local branch `<name>` already exists.".
- **`busy`:** when it isn't null, every action becomes null, with `busy` as the reason.
- **`switchNotice`** builds the notice text from parts, and joins git's messages into `banner`:
  - "Switched to `<name>`.", with "Your uncommitted changes came along." when `carried` and there was no stash;
  - "Checked out `<name>` as a new branch tracking `<remote>/<name>`.";
  - "Created `<name>` at `<short hash>` and switched to it." (used by step 4);
  - with a pull: Pull's notice for the target, from its tip `before` and HEAD `after` the reload;
  - "Brought your changes." for `{restored: true}`;
  - for `{restored: false}`: "Your changes didn't apply cleanly: the stash “`<name>`” keeps them, and conflicted files show in Uncommitted.", with git's message in the banner;
  - "The pull failed." and "The post-checkout hook failed.", with git's messages in the banner;
  - `failure` when the stash was kept or the pull or the hook failed.

### `sync.js`

- `BUSY_REASONS.checkout` is "A branch switch is running.".
- `actionStates` returns `checkout: { enabled, reason }`, gated by the running action as `remove` is.
- `pullBlocker(tracking)` is exported unchanged.

### The page's flow (`main.js`)

- Switching runs through the action gate, as Remove does: it checks `actionBlocker('checkout')`, sets `running: 'checkout'`, and requests `switchBranch` with:
  - `head`: the page's `{branch: refs.head.ref, commit: refs.head.hash}`;
  - `target` and `pull`: from the row;
  - `agentSession`: whether a Claude Code session works in the page's worktree, from `worktreeStatuses`.
- `{switched: false}` clears the busy state without a notice. Otherwise the action finishes as Fetch and Pull do: the notice comes from `switchNotice` after the reload. A failure reply goes to the error banner.
- `carried` is true when the Uncommitted count was above 0 before the switch.
- `showWorktree` rows switch the window to that worktree, as a worktree label's Switch to Worktree does.
- `tracks` loads when the popover opens, and again on each refresh while it stays open. A failure leaves the counts unknown.

### The branch button and popover (`branches-view.js`)

- **Inputs:** the head (branch and short hash), the action state, the rows, the counts' state, and handlers for picking a row and for opening the popover.
- **The button,** in the footer before the tracking state:
  - reads the branch's short name, or `Detached at <short hash>`, or "Switching…" while a switch runs;
  - is hidden while the action states are null or HEAD is unborn;
  - opens the popover above it, placed as the worktree popover is placed under its button.
- **The popover's states:**
  - **open, counts loading:** rows without counts;
  - **counts loaded:** each local row shows its ↑/↓, or "upstream gone";
  - **counts failed:** rows without counts, and a line saying the counts couldn't load;
  - **filtered:** only the rows `filterRows` keeps, or "No branches match";
  - **busy:** rows disabled, with the busy reason as their tooltip;
  - **detached:** no row is marked current.
- **Rows:**
  - a local row shows its name, its counts or `in <folder>`, and, when it has `pull`, a Switch and Pull button with that label;
  - a remote row shows its name, or is disabled with its reason as tooltip;
  - the current row is marked and inert.
- **Keyboard:**
  - focus starts in the filter;
  - ↑ and ↓ move the highlight among enabled rows, and typing resets it to the first enabled match;
  - Return picks the highlighted row's action, and Esc closes.
- Picking a row closes the popover, and the action runs.

### Mock bridge

- **`tracks`** replies with the recorded output. With `branch`, it replies with only that branch's line.
- **`switchBranch`** and **`createBranch`** reply with a delayed success: `{switched: true, branch}` and `{}`.
- **Overrides:**
  - `?actionError=switch` or `?actionError=createBranch` replies with git's message for a branch checked out in another worktree, or for an invalid branch name;
  - `?switchReply=stashKept`, `pullFailed` or `hookFailed` replies with that outcome and a multi-line git message.

## Verification

Tests come first, following the `tdd` skill.

- **`node --test 'web/test/**/*.test.js'`:**
  - **`parse.test.js`:** each track form, the recorded `tracks`, and the refusal of an unknown form;
  - **`branches.test.js`,** on the recorded `scripted.json` replies:
    - **ordering:** the current branch first, case-insensitive order;
    - **tracking:**
      - `b` behind, with `Switch and Pull ↓N`;
      - `abandoned` gone, without Switch and Pull;
      - a diverged branch (counts given in the test) without Switch and Pull;
    - **other rows:**
      - branches checked out in the scripted worktrees as `showWorktree`;
      - `origin/remote-only` as the only remote row, and a taken local name disabled;
    - **state:**
      - the busy state;
      - the filter;
      - `localNameOf` with a remote whose name has a slash;
    - **`switchNotice`:** each reply shape, and their combinations;
  - **`sync.test.js`:** the `checkout` state and its busy reason blocking the other actions, and theirs blocking it;
  - **`bridge.test.js`:** the mock `tracks` with and without `branch`, `switchBranch`, `createBranch` and the overrides.
- **`swift run make-fixtures`** re-records the fixtures, and `swift test` still passes.
- **Mock-mode review** with `scripts/dev.sh`, on `scripted.json`:
  - the button;
  - the popover's rows, counts, gone note, worktree rows, remote row and disabled row;
  - the filter, with and without matches;
  - the keyboard;
  - the busy state during the delayed reply;
  - each notice, with `?switchReply=stashKept|pullFailed|hookFailed` and `?actionError=switch`.
- **A launch, asked first,** on a scratch clone with a bare remote in the scratchpad:
  - a clean switch;
  - carried changes;
  - Bring Changes, clean and conflicting;
  - a remote branch;
  - Switch and Pull after a commit on the remote;
  - the agent sheet with a Claude Code session in the worktree;
  - a branch checked out in another worktree.

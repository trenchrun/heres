# Step 4 — Worktrees in the page

## Goal

Label branches and detached HEADs checked out in other worktrees, in the log and the details pane. List commits that only other worktrees' detached HEADs reach in the All branches log. The scripted repo gains worktrees of each kind, and the README gains worktree labels and the git floor.

## Files affected

- `Sources/RepoBuilder/ScriptedRepo.swift`: worktrees on existing branches (one locked), a detached worktree with its own commit, and a stale one.
- `Sources/make-fixtures/main.swift`: records the All branches log with `heads`, and the commits only it holds.
- `web/test/fixtures/scripted.json`: regenerated.
- `web/js/parse.js`: `parseWorktrees`.
- `web/test/parse.test.js`.
- `web/js/labels.js` (new): the worktree marks, the detached heads, and `refLabels`, moved here from the log view.
- `web/test/labels.test.js` (new).
- `web/js/log-view.js`: uses `labels.js`, and draws the worktree mark and label.
- `web/js/details-view.js`: draws the worktree mark and label.
- `web/js/main.js`: keeps the repo root, passes `heads` with the All branches scope, and re-shows the history when worktrees change.
- `web/css/app.css`: the worktree mark and label.
- `README.md`: worktree labels, and git 2.36 at runtime.

## Change surface

### Parsing and labels

```js
/** @typedef {{ path: string, head: string|null, branch: string|null, detached: boolean, bare: boolean,
               locked: string|null, prunable: boolean }} Worktree */
/** Reads `worktree list --porcelain -z` output. */
export function parseWorktrees({ worktrees }) // parse.js → Worktree[]

/** @typedef {{ branches: Map<string, { path: string, locked: string|null }>,
               detached: { hash: string, path: string, locked: string|null }[] }} WorktreeMarks */
/** The worktrees other than the window's own (`root`), without bare, prunable or unborn ones. */
export function worktreeMarks(worktrees, root) // labels.js → WorktreeMarks
/** The other worktrees' detached HEADs, deduplicated, in list order, for the All branches log. */
export function detachedHeads(marks) // labels.js → string[]

/** @typedef {{ kind: 'head'|'current'|'local'|'remote'|'tag'|'worktree', text: string, title: string, worktree: boolean }} Label */
/** The labels each commit shows, by hash. */
export function refLabels(refs, head, marks) // labels.js → Map<string, Label[]>
```

- **`parseWorktrees`:**
  - Lines end with NUL, and an empty line ends each record. Each record starts with `worktree <path>`.
  - `HEAD <hash>`: forty or sixty-four zeros mean `head: null`.
  - `branch <ref>` sets `branch`; `detached` and `bare` set their flags.
  - `locked` alone is `locked: ''`; `locked <reason>` is the reason. `prunable <reason>` sets `prunable`.
  - Other attribute lines are ignored, since git may add attributes.
  - It throws, naming what it expected, for: non-empty output not ending in NUL; a record not starting with `worktree `; a `HEAD` value that isn't a 40- or 64-digit hex hash.
- **`worktreeMarks`** leaves out:
  - the worktree whose `path` equals `root` (git prints real paths, as `rev-parse --show-toplevel` does);
  - bare and prunable entries, and unborn heads.

  It maps each remaining `branch` to its worktree, and lists each remaining detached HEAD.
- **`refLabels`** keeps today's labels and order (detached HEAD, current branch, local, remote, tags), plus:
  - a local branch in `marks.branches` gets `worktree: true` and the title `<refname> (checked out in <path>)`, or `(checked out in <path>, locked)`, or `(checked out in <path>, locked: <reason>)`. The current branch is never marked.
  - each detached entry adds a `worktree` label after the current branch: text is the path's last component, title is `Detached HEAD of the worktree at <path>`, plus ` (locked)` or ` (locked: <reason>)`.

  Every other label has `worktree: false`.

```js
const marks = worktreeMarks(parseWorktrees(refsReply), state.root);
const heads = detachedHeads(marks);  // sent as the All branches log's `heads` when not empty
```

### Views

- **Log view:** `setData` takes `marks` and computes labels with `refLabels`. `labels(hash)` returns them as today.
- **Log and details pane** draw:
  - a local label with `worktree: true` as today's local label plus a worktree mark that tells it apart;
  - a `worktree` label in a style of its own, distinct from branches, remotes, tags and HEAD.

  Tooltips come from `title`.

### Page rules (`main.js`)

- The page keeps `repoInfo.root` from start-up.
- `fetchHistory` passes `heads` with the All branches scope when `detachedHeads` isn't empty. It sends no `heads` otherwise, for any other scope, and while a range is open.
- A change in the refs reply's `worktrees` re-shows the history.

### Scripted repo

All of this is added after "Empty commit" and before the uncommitted changes, so earlier hashes stay as they are:
- Branch `y` checked out in a linked worktree, folder `y`.
- Branch `x` checked out in a linked worktree, folder `x`, locked with reason `agent running`.
- **"Detached work":**
  1. Create a temporary branch at "Large file", check it out, and commit `scratch.txt` as "Detached work".
  2. Check out `main` again.
  3. Add a worktree in folder `agent-detached`, detached at that commit.
  4. Delete the temporary branch.

  Only that worktree's HEAD reaches the commit.
- A worktree in folder `stale`, detached at HEAD, whose folder is then removed (prunable).

### Fixture recorder

- After the plain All branches log, `make-fixtures` records `log` with `{ scope: 'all', heads: [<agent-detached HEAD>] }`. It reads the hash with `revParse("worktrees/agent-detached/HEAD")`.
- It records the commits of that log as it does for the plain one, so "Detached work" opens in mock mode.
- The recorder from step 1 maps the worktree paths to `/fixtures/y`, `/fixtures/x`, `/fixtures/agent-detached` and `/fixtures/stale`.

### README

- **"What it does":** labels for branches and detached HEADs checked out in other worktrees, and the All branches log listing the latter's commits.
- **Requirements:** git 2.36 or later at runtime. Apple's git from Command Line Tools 16 or Xcode 16 qualifies.

## Verification

Tests first, per the `tdd` skill. `node --test 'web/test/**/*.test.js'` and `swift run make-fixtures` pass. The plain All branches log still has 22 commits.

**`parse.test.js`**
- The scripted refs reply's worktrees: the main worktree at `/fixtures/scripted`; `y`; `x` locked with `agent running`; `agent-detached` detached; `stale` prunable.
- Synthetic records:
  - `locked` without a reason;
  - a bare entry;
  - an unborn HEAD;
  - a 64-digit hash;
  - an unknown attribute, which is ignored.
- The three rejections.

**`labels.test.js`**
- `worktreeMarks` on the scripted worktrees with root `/fixtures/scripted`:
  - `y` and `x` are branches, and `agent-detached` is detached;
  - `stale` and the main worktree are left out.
- With root `/fixtures/y`: `main` is marked, and `y` isn't.
- `detachedHeads` deduplicates two worktrees on one commit.
- `refLabels`:
  - `y`'s title is `refs/heads/y (checked out in /fixtures/y)`.
  - `x`'s title is `refs/heads/x (checked out in /fixtures/x, locked: agent running)`.
  - "Detached work" gets the `agent-detached` label, after HEAD and the current branch.
  - Today's labels and their order are unchanged without marks.

**Mock-mode review in Safari** (`?mock`):
- `y` and `x` show the worktree mark, with the tooltips above.
- `main`, the window's own branch, has no mark.
- "Detached work" is listed in All branches with its `agent-detached` label. It isn't listed with the `refs/heads/x` scope, where `x` still shows its mark.
- No label for `stale`.
- The details pane of "Work on y" shows `y`'s marked label.

**Launch, asked first,** of the built app on a scratch repo with a linked worktree. Each of these updates the labels within a second, with no ⌘R:
- `git switch` to another branch in the worktree;
- `git worktree lock --reason test`;
- a commit on a detached HEAD in a second worktree;
- `git worktree remove`.

## Left out

Opening a worktree from its label, and refreshing when a worktree's folder is deleted outside git: both are out of scope (summary).

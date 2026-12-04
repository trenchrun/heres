# Worktree overview — plan summary

## Goal

See what each of a repository's worktrees does at a glance: its branch, its work since the base branch, its uncommitted changes, how recently it changed, the files it shares with other worktrees, and whether it can be cleaned up. The window shows it in a popover from the worktree switcher and marks each dirty worktree's HEAD in the graph. Native context menus act on worktrees, commits and refs where WebKit's text menu shows today. Agents get the same overview from `heres worktrees` and the MCP tool `read_worktrees`.

## Scope

- **The base** is detected per repository, never set by the user:
  - the branch `refs/remotes/origin/HEAD` points at, when that branch exists (Claude Code's worktrees branch from it by default);
  - else `refs/heads/main`, else `refs/heads/master`;
  - else none: entries then have no comparison, overlap, merged state or remove hint.
  - A branch cut from another feature branch is measured against the same base, so its parent's commits count as its own.
- **An entry per worktree,** in `worktree list` order (main first), bare entries left out:
  - **From the list:** path, branch or detached HEAD, HEAD (none when unborn), main or linked, lock and its reason, and prunable (its folder is gone).
  - **Description:** the branch's `branch.<name>.description`.
  - **Upstream gone:** the branch's upstream is configured, but its remote-tracking ref no longer exists.
  - **Uncommitted:** the number of paths `git status` lists in the worktree (staged, unstaged, untracked).
  - **Last activity:** the later of HEAD's commit time and the newest modification time among those paths.
  - **Against the base** (a live worktree with a born HEAD):
    - commits ahead and behind;
    - the merge base;
    - **Files:** the files changed between the merge base and the working tree. This is the list `heres diff --merge-base <base>` shows in that worktree, counted by the same rule as `range-review`'s working-tree range. A rename counts once, and its old path joins `paths`.
  - **Merged:**
    - **by ancestry:** HEAD is an ancestor of the base;
    - **by content:** a first-parent base commit since the merge base holds the branch's version of every path the branch changed. The entry names that commit. This catches squash merges, and needs no writes.
  - **Overlaps:** other unmerged worktrees whose `paths` share a path with this one's, and the shared paths. Matched by path, not by hunk.
  - **Hints,** for linked worktrees only. Each is a command to copy that runs from any folder: `git -C '<common dir>' worktree …`.
    - `remove '<path>'`: merged, clean and not locked;
    - `prune`: the folder is gone and the worktree isn't locked;
    - `unlock '<path>'`: locked, and otherwise merged and clean, or with its folder gone.
  - **Error:** a worktree whose reads fail gets git's message. The other entries still show.
- **The popover:**
  - The toolbar's worktree `<select>` becomes a button with the same label (`worktreeOptions`). It is hidden while the repository has one worktree, as today, and opens the popover.
  - **The popover:**
    - It names the base, or says that none of `origin/HEAD`, `main` and `master` exists.
    - It shows one row per entry, the shown worktree marked.
    - A row's text: its name and branch, ahead and behind, files, uncommitted count or "clean", last activity, the description, and notes for merged, upstream gone, locked, folder missing and overlaps. An overlap note names the other worktrees and the shared paths.
  - **Actions:**
    - Clicking a row switches to that worktree, as the `<select>` does.
    - Review switches to it and opens its work since the base: the working-tree range from its merge base, as `heres diff --merge-base <base>` opens it.
    - Copy copies a hint's command.
    - A prunable row can't be switched to.
  - It loads when it opens, and again on each refresh (focus, ref change, ⌘R) while it stays open. It shows loading, failure (with Retry) and per-row error states.
- **Changes marks in the graph:**
  - Each worktree whose `git status` lists paths gets a label on its HEAD commit, showing the count. The label's tooltip reads `<n> uncommitted changes in <path>`.
  - Other worktrees' counts load with the history on each refresh (focus, ref change, ⌘R). The shown worktree's count follows its live uncommitted reply.
  - The details pane shows the same labels.
- **Context menus** replace WebKit's text menu on the log's rows and labels, the changes marks and the overview's rows. They are native menus. Text selections in the details and diff panes, and the comment editor, keep the default menu.
  - **A worktree's menu** opens on its branch label or detached label in the log, its changes mark, and its overview row:
    - Switch to Worktree, disabled for the shown one;
    - Review Work Since `<base>`, as the row's Review button;
    - Show Uncommitted Changes, disabled when it's clean;
    - Copy Path, Copy Branch Name (for a branch), Reveal in Finder;
    - on an overview row, Copy Remove Command, Copy Unlock Command or Copy Prune Command when the row has that hint.
    - A prunable worktree's menu has only Copy Path and its hints.
  - **A commit row:** Copy Hash, Copy Subject and Copy Link (its `heres://open` URL, as `heres link` prints it).
  - **A branch or tag label:** Copy Name, unless it's a worktree's label.
  - A label's or mark's items come first, then a separator and its row's commit items.
  - The menu acts on the row it opened on, without changing the selection.
- **`heres worktrees [--all]`** prints the current directory's repository's overview as JSON, computed by GitCore without the app.
  - **Compact by default:** path, branch, ahead, behind, files, uncommitted, last activity and merged, plus lock, folder missing, overlaps, hints and error when present.
  - **`--all`** adds HEAD, the merge base, the merging commit, the description, upstream gone and every path.
  - Output stays within the agent settings' size limit by shortening the longest path lists first.
  - A folder named `worktrees` opens as `heres ./worktrees`.
- **MCP:**
  - The tool `read_worktrees` (`repo`, `all`) returns what `heres worktrees` prints. It is in a new tool group, switched by `mcpWorktreeTools`, on by default.
  - The Settings page shows it in the MCP server section, with its cost. The server's instructions say when to use it.
- **Skill and docs:**
  - The `heres` skill's description and core mention `heres worktrees`, within their caps.
  - The README covers the overview, the marks, the command, the tool and its setting.
  - `CLAUDE.md` gets the command and the Architecture changes. The parsing rule gains the overview as an exception. Approving this plan approves the `CLAUDE.md` edits its steps list.

## Out of scope

- Watching other worktrees' folders, or refreshing their numbers on a timer.
- Overlap by hunks.
- Choosing the base in the app, or a base per worktree for stacked branches.
- Creating, removing, locking, unlocking or pruning worktrees, and deleting merged branches (`git branch -D`): Heres shows commands to copy.
- Agent statuses and routing Sends by worktree: `agent-status`.
- A menu command or shortcut for the overview.
- An MCP resource for the overview.
- **Further context-menu items:**
  - commits: Compare with Working Tree, Review Range to HEAD, Compare with Selected Commit;
  - branches: Show Only This Branch, Review Branch's Work;
  - file rows: Copy Path, Reveal in Finder;
  - Open in Terminal, since there's no telling which terminal app the user runs.

## Approach

1. **GitCore computes the overview.** The page, the CLI and the MCP server show the same model, so the logic lives once, in Swift: `WorktreeOverview`, read through `GitClient`. This makes an exception to "Parsing lives in JS", recorded in `CLAUDE.md`. The page receives the model as JSON and only lays it out.
2. **Reads,** verified on Apple git 2.39.5 in scratch repos and on this repository. Every command is a read and runs under the existing read environment.
   - **Base:** `for-each-ref --format=%(refname)%00%(symref)%00%(objectname)` over `refs/remotes/origin/HEAD`, `refs/heads/main` and `refs/heads/master`. A symref's `objectname` is its target's commit.
   - **Repository level:**
     - `worktree list --porcelain -z`: GitCore's `Worktree` gains HEAD, branch and lock.
     - `config -z --get-regexp ^branch\..*\.description$` prints `<key>\n<value>\0` per branch, or exits 1 when none is set.
     - `for-each-ref --format=%(refname)%00%(upstream)%00%(upstream:track,nobracket)` over the worktrees' branches prints `gone` for a gone upstream.
     - `log --no-walk --format=%H%x00%ct` gives every HEAD's commit time at once.
   - **In each live worktree's folder,** at most 4 worktrees at once:
     - `status`, as the uncommitted request runs it;
     - modification times of up to 1,000 of its paths, read without following symlinks or leaving the worktree;
     - against the base:
       - `merge-base --all`;
       - `rev-list --left-right --count`;
       - `diff-index` (raw and numstat, Git LFS's filter off) and `diff-tree --name-only` from the merge base, filtered as `range-review` filters them.
   - **Merged by content:**
     1. `rev-list --first-parent --max-count=60 <base> ^<merge base> -- <paths>` lists the base commits that touch the branch's paths, newest first. The paths come from `diff-tree` between the merge base and HEAD, and the check runs only for 1 to 1,000 of them.
     2. `diff-tree --stdin -r -z --raw --no-renames -- <paths>` compares each candidate with HEAD. Its input is `<candidate> <HEAD>` lines, at most 7.8 KB for 60 candidates. Its output lists only the candidates that differ, each as its hash, followed by `:`-prefixed raw entries and their paths.
     3. The newest candidate missing from the output holds the branch's changes.

     On this repository's six squash-merged worktrees, this found all six. A gone upstream found one, and comparing with the base's tip found one.
   - GitCore reads paths out of one command's output to build the next command or file reads, as the `blobs` request already does. What it returns to the page is the model.
3. **Bridge.**
   - New request: `worktrees {full}` → `{overview}`. Without `full`, it carries the base, and entries carry only the list's fields and the uncommitted count, for the marks.
   - Changed request: `showWorktree {path, open?}`. With `open: "work"`, the window detects the base, reads the merge base of the base and the worktree's HEAD, and opens the working-tree range from it in that worktree. With `open: "uncommitted"`, it opens the Uncommitted mode there. The merge base is read before switching, so a failure leaves the window as it was and reaches the asking page as a notice. Swift reads it, so a label's menu can open the work without the overview loaded.
   - New request `contextMenu {items, x, y}` → `{chosen}`:
     - Swift shows the items as an `NSMenu` at the point, in CSS pixels from the viewport's top left, and replies with the chosen item's id, or null.
     - An item is `{id, title, enabled?}` or `{separator: true}`.
     - Up to 30 items, each title at most 200 characters.
   - New request `revealInFinder {path}`: a listed worktree's folder, checked as `showWorktree` checks it.
   - New request `link {commit}` → `{url}`: `OpenTarget`'s URL for the commit in the page's worktree.
4. **Page.** Pure modules turn the model into rows and the marks' labels, and decide each context menu's items and their actions. The views draw them and catch the right-clicks. The switcher's `<select>` gives way to the button and its popover.
5. **CLI and MCP.** `heres worktrees` opens the current directory's repository through GitCore and prints the model's compact or full form. `read_worktrees` shares that output.
6. **Fixtures.** The scripted repo gains worktree states: a dirty worktree with fixed modification times, two overlapping worktrees, a content-merged clean worktree, a branch description and a gone upstream. None of them change main's commits, so existing hashes stay. The recorder writes recorded paths in place of real ones everywhere in the `worktrees` reply.

## Dependencies

None new. Swift 6.1.2 (tools 6.0, Swift 6 language mode), Node 24, macOS 14, git ≥ 2.36 at runtime, all unchanged; every flag used exists in 2.36. The popover uses the HTML Popover API, which macOS 14's WebKit (Safari 17) supports.

## Open questions and defaults

| Question | Default, and why | What would change it |
|---|---|---|
| Squash merges the content check misses | When the base changed the same paths before the squash commit, no base commit holds the branch's exact versions, so no merged state or remove hint shows. Telling these apart needs `merge-tree --write-tree`, which writes objects | A read-only way to test a merge's result |
| Search bounds of the merged check | 60 candidate commits and 1,000 paths: one `diff-tree` call within the runner's 8 KiB stdin, and pathspecs well under the argument limit | Missed merges in long-lived repos: batch the candidates |
| A gone upstream | Shown as its own note, not as merged: a remote branch deleted without merging would otherwise read as merged | — |
| Cost of the marks | Each refresh runs one `status` per other live worktree, at most 4 at once. Fine for this repo's 7 worktrees; slower in large repos with many worktrees | Slow refreshes: compute the marks only while the overview is open |
| `mcpWorktreeTools` default | On, like the other tool groups; its cost shows in Settings | — |
| Claude Code's `worktree.baseRef: "head"` | Such worktrees started from local HEAD, so commits of the branch they started from count as ahead | — |

## Risk and rollback

- **Blast radius:**
  - New reads in other worktrees' folders.
  - The toolbar's switcher, and the log's and details pane's labels.
  - Right-clicks in the log, on the marks and on the overview's rows.
  - The bridge: `worktrees`, `contextMenu`, `revealInFinder`, `link`, and `showWorktree`'s `open`. Reveal in Finder only opens Finder.
  - A new CLI subcommand, a new MCP tool group, and a settings key `mcpWorktreeTools`. Unknown keys are ignored on read and kept on write, so older builds accept the file.
- **Read-only guarantee:**
  - Every added command is a read, and none locks or writes the index (`status` runs with `GIT_OPTIONAL_LOCKS=0`; diffs use `diff-index` and `diff-tree`).
  - As with today's `status`, Git LFS's clean filter may store a changed LFS file's version in the shared `.git/lfs/objects` when `status` runs in another worktree.
  - The integration test checks that the common dir and every worktree's git dir are unchanged.
- **What could break:**
  - Refreshes slow down in large repos with many worktrees (Open questions).
  - Regenerated fixtures change the `refs` reply's worktree list. Tests that read the scripted worktrees update their expectations to the new worktrees, without weakening them.
  - Agents reading a `heres worktrees` path list cut short by the size limit see its `pathCount` instead of every path.
- **Rollback:** revert the steps' commits. `mcpWorktreeTools` becomes an unused key, and there's nothing to migrate.

## Step index

Expected size: about 2,850 lines including tests. That's a high workload, comparable to `agent-notes` and `mcp-server`.

| # | Step | Depends on | Verified by |
|---|---|---|---|
| 1 | GitCore: one worktree's state: `Worktree`'s new fields, the uncommitted count, the newest modification time, the comparison with a base (counts, merge base, files and paths by the range rule) and the merged check | — | `swift test`: builders' arguments; list parsing; integration on temporary repos (dirty, renamed, reverted and untracked files, ancestor and squash merges, a squash after concurrent base changes, unrelated histories, unborn HEAD, the path and candidate caps, symlinked folders, `.git` unchanged) |
| 2 | GitCore: the overview: base detection, descriptions, upstream gone, last activity, overlaps, hints, per-entry errors, `workBase()`, the `worktrees` bridge request, the scripted worktree states and their recording, the parsing-rule exception in `CLAUDE.md` | 1 | `swift test` (base order, overlap, each hint, shell quoting, a failing worktree, `workBase()` and its failures, `worktrees` decoding and reply); `swift run make-fixtures` |
| 3 | The overview popover: the switcher button, rows and their states, Review through `showWorktree`'s `open` (work and uncommitted, the merge base read by the window before switching), Copy, README | 2 | `node --test` (rows from the recorded overview); `swift test` (`showWorktree` decoding); mock-mode review in Safari; a launch, asked first, on a repo with worktrees |
| 4 | Changes marks on dirty worktrees' HEADs in the log and details pane, README | 2 | `node --test` (marks from the recorded reply and the shown worktree's status); mock-mode review in Safari |
| 5 | Context menus: `contextMenu` as a native `NSMenu`, `revealInFinder`, `link`; the worktree menu on labels, marks and overview rows; commit rows' and ref labels' copy items; README | 3, 4 | `node --test` (each target's items and their actions); `swift test` (the three requests' decoding and limits); mock-mode review in Safari; a launch, asked first, to check the menus and their positions |
| 6 | `heres worktrees [--all]`: compact and full output within the size limit, help, the skill's mention, README, `CLAUDE.md` | 2 | `swift test` (output forms, size limit, usage errors, on temporary repos); the skill caps' tests |
| 7 | MCP `read_worktrees` in the `mcpWorktreeTools` group: the setting, its Settings row and cost, the instructions, README, `CLAUDE.md` | 6 | `swift test` (tools listed per switch, the call, the group's cap, settings decoding); `node --test` (settings rows); `swift run make-fixtures` |

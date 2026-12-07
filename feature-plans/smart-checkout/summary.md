# Smart checkout — plan summary

## Goal

Switch branches without leaving Heres. You pick a branch from a switcher in the footer, with ⌘B, or from a branch label's menu, and Heres switches to it.

Uncommitted changes come along. Git carries the ones that don't clash. When git refuses, Bring Changes stashes them, switches, and restores them on the new branch.

Three more actions:
- A remote branch checks out as a local branch that tracks it.
- Switch and Pull fast-forwards the branch it switches to.
- New Branch creates a branch at a commit.

## Scope

- **The switcher.**
  - **Button.** A footer button before the tracking state names the checked-out branch, or reads `Detached at <short hash>`. It opens the switcher popover, and so does Repository › Switch Branch… (⌘B). It is hidden until the history loads, and while HEAD is unborn.
  - **Popover contents,** in order:
    1. a filter field;
    2. Local branches: the checked-out one first and marked, then the rest in case-insensitive alphabetical order;
    3. Remote branches that no local branch tracks, in the same order;
    4. New Branch….
  - **A local row** shows its name, its ↑/↓ against its upstream, or a gone-upstream note.
    - The counts come from the `tracks` read, which loads when the popover opens and again on each refresh while it stays open.
    - Clicking the row switches to the branch.
    - A row whose Switch and Pull is available shows a Switch and Pull button, labelled `Switch and Pull ↓N` when the branch is behind.
    - A branch checked out in another worktree reads `in <folder>`. Clicking it switches the window to that worktree, as a worktree label's Switch to Worktree does. Git can't check out one branch in two worktrees.
  - **A remote row** checks out a local branch of the same name, tracking it. The row is disabled, with the reason, when a local branch of that name already exists.
  - **Keyboard:**
    - focus starts in the filter;
    - ↑ and ↓ move the highlight among enabled rows;
    - Return activates the highlighted row, and Esc closes the popover.
  - **While an action runs,** rows are disabled with its reason. The popover closes when an action starts.
- **Label menus.**
  - **A local branch label not checked out anywhere:** Switch to `<name>`, then Switch to `<name>` and Pull (with `↓N` when the branch is behind) where available. Copy Name follows.
  - **A remote branch label:**
    - Check Out `<name>`, which creates the local branch;
    - or Switch to `<local>`, when a local branch tracks it;
    - or a disabled item with the reason, when the name is taken.
  - **Labels of branches checked out in a worktree** keep the worktree menu and its Switch to Worktree.
  - **The commit menu** gains New Branch from Here….
- **Switching** is one action, `switchBranch`:
  - **Targets:**
    - a local branch;
    - a remote branch, which creates a local branch tracking it;
    - a new branch at a commit.
  - **Checks.** HEAD's branch and commit, and the target's tip, must still be what the page showed; otherwise the action refuses with the reason.
  - **A sheet confirms first** when:
    - a Claude Code session works in this worktree;
    - HEAD is detached and holds commits that no branch, tag or remote branch contains. The sheet says how many are left behind.
  - **Changes git can carry come along,** and the notice says so.
  - **Bring Changes.** Git can refuse because the switch would overwrite uncommitted changes, untracked files included. A sheet then shows git's message, with Bring Changes and Cancel. Bring Changes:
    1. stashes the changes, untracked files included, with the message `Heres: <from> → <to>`;
    2. switches. If the switch fails, it applies the stash back on the unchanged HEAD, drops it, and shows the failure;
    3. pulls on the now clean tree, when the action is Switch and Pull;
    4. applies the stash, keeping what was staged, and drops it once it applies cleanly.
    - When applying conflicts, or can't restore an untracked file the new branch tracks, the stash stays. The conflicted files show in Uncommitted, and the notice names the stash.
    - Once the stash exists, every failure says which stash holds the changes, until they are applied and the stash is dropped.
  - **Other refusals** show git's message in the error banner, as Pull's do. These are a branch checked out in another worktree, a merge, rebase, cherry-pick, revert or bisect in progress, and an invalid name.
  - **A post-checkout hook that fails** after the switch shows its message, and the switch stands.
- **Switch and Pull** applies to a local branch target whose upstream exists and hasn't diverged, the rule Pull applies to the checked-out branch.
  - It switches, then runs Pull's fetch and fast-forward.
  - A pull failure after the switch shows git's message, and the switch stands.
  - The notice says how the branch moved.
- **New Branch.**
  - **Where it starts:**
    - from the popover and Repository › New Branch… (⇧⌘N), at HEAD's commit;
    - from a commit's menu, at that commit.
  - **A dialog** shows:
    - a name field;
    - the start: a branch name, or a short hash and subject;
    - Switch to It, on by default;
    - Create. It is disabled with the reason while the name is empty, breaks git's branch-name rules, or is taken. A name that clashes with a folder of branches counts as taken, such as `feat` beside `feat/x`.
  - **With Switch to It on,** creating and switching run as one `switchBranch`, with the same checks and sheets. With it off, `createBranch` creates the branch without switching.
  - New branches never track an upstream.
- **One action at a time,** shared with Fetch, Pull, Download, Remove and Clean Up. While a switch runs, the others say "A branch switch is running."
- **Docs:**
  - the README and `docs/cli.md`;
  - `CLAUDE.md`: the Architecture's GitCore bullet, and the user actions under "Never changes your work unasked". Approving this plan approves those edits;
  - the testing note's list of writing builders (`.claude/skill-notes/tdd.md`).

## Out of scope

- Discarding local changes (force checkout).
- Leaving changes stashed on the old branch. Heres shows and manages no stashes beyond the one Bring Changes makes and drops.
- Checking out a commit or a tag (detached HEAD).
- Renaming, deleting, pushing or publishing branches, and setting upstreams. Clean Up already deletes merged branches.
- Merge, rebase, and resolving conflicts in Heres.
- Switching another worktree's branch from this page.
- Checkout from the CLI, the MCP server or the skills: agents run git.
- Sorting branches by recency.

## Approach

1. **The boundary.**
   - `switch` and `stash` join GitCore's subcommands. Only the action builders use them, marked as writing. `branch` gains a create builder.
   - New reads, each run under the read environment:
     - **`tracks`** runs `for-each-ref --format=%(refname)%00%(upstream:track,nobracket)` over `refs/heads`, or over one branch. `for-each-ref` prints untranslated plumbing text: `ahead N`, `behind N`, `ahead N, behind M`, `gone`, or empty when up to date or without an upstream. Clean Up already relies on `gone`.
     - **The left-behind count:** `rev-list --count HEAD --not --branches --tags --remotes --`.
     - **HEAD's branch and commit.**
     - **The stash's entries:** `log -g --format=%gd%x00%H%x00%gs refs/stash`.
2. **Git commands.** All were verified on git 2.54 in scratch repos, and every flag exists in 2.36. Option values go as `--option=value`, and each positional comes after `--end-of-options`.
   - **Switch:** `switch --no-guess --quiet --no-progress --no-recurse-submodules --end-of-options <branch>`.
   - **Remote:**
     - `switch … --create=<local> --track --end-of-options refs/remotes/<remote>/<name>` sets `branch.<local>.remote` and `.merge` from the full ref.
     - The local name is the ref without `refs/remotes/<remote>/`, matching the longest configured remote name.
   - **New branch:** `switch … --create=<name> --no-track --end-of-options <start>` to switch, or `branch --no-track --end-of-options <name> <start>` to only create it.
   - **Refusals:**
     - Local changes or untracked files the switch would overwrite: exit 1, and nothing changes. A refused `--create` makes no branch.
     - Another worktree's branch, an operation in progress, or an unknown ref: exit 128.
     - A failing post-checkout hook: its exit code, after the switch.
     - So a switch is blocked when it exits 1 and HEAD hasn't changed.
   - **Bring Changes:**
     - `stash push --include-untracked --quiet --message=<m>` makes the stash.
     - Reading the newest stash entry right after gives its hash and confirms its message.
     - When git prints "No local changes to save" and exits 0, no stash was made. That shows as `refs/stash` unchanged.
     - `stash apply --index --quiet <hash>` applies it. The stash is shared by all worktrees, so applying by hash restores these changes even if another worktree stashes in the meantime. `--index` keeps what was staged.
     - `stash drop --quiet stash@{<n>}` drops it, with `n` looked up by hash just before.
     - On a conflict, git writes the working tree with conflict markers, prints "Index was not unstashed", exits 1 and keeps the stash.
     - An untracked file the target tracks: git prints "already exists, no checkout", restores the tracked changes, and exits 1.
   - **Switch and Pull** runs Pull's own `fetchBranchRemote` and `fastForward`.
   - **Hooks:** post-checkout runs as configured, with the runner's PATH. git-lfs installs one.
3. **Who decides what.**
   - **GitCore** runs the whole switch flow in `GitClient.switchBranch`: checks, questions, commands and outcomes. It asks its questions through an `ask` callback, so tests answer them in a script.
   - **Swift's bridge** maps each question to a sheet on the window, and replies once the flow ends.
   - **A pure JS module** decides the popover's rows, each action's availability, the menu items, the branch-name rules and the notices.
4. **Mock mode.**
   - The scripted repo gains a local branch `b` tracking `origin/b`, set at the "Octopus merge" commit so `b` is behind it and not ahead, and a remote-only `origin/remote-only`. Both remote refs point at existing commits, so recorded hashes stay.
   - The mock bridge answers `tracks`, `switchBranch` and `createBranch`, with a delayed success for the actions. Sheets exist only in the app.
   - `?actionError=switch|createBranch` makes that action fail with git's message.
   - `?switchReply=stashKept|pullFailed|hookFailed` replies with that outcome, to review its notice.

## Dependencies

None new.
- The runtime floor stays git 2.36. `switch` arrived in 2.23, `--end-of-options` in 2.24, and `stash push --include-untracked`, `stash apply --index` and `%(upstream:track,nobracket)` are older still.
- Minimum macOS 14, unchanged. The popover uses the HTML Popover API, as the worktree overview does.

## Open questions and defaults

| Question | Default, and why | What would change it |
|---|---|---|
| Confirm every switch | No. Switching back undoes a switch that nothing blocked. Sheets show only for an agent session, commits left behind, and Bring Changes | Switches done by mistake |
| Branch order | The checked-out branch first, then case-insensitive alphabetical, with the filter for long lists | Many branches: sort by tip commit date |
| New branches' upstream | Never (`--no-track`), so a branch started from `origin/main` doesn't pull from or push to `main` | Wanting git's `branch.autoSetupMerge` behaviour |
| A stash kept after a conflict | You resolve the conflicts in your editor, then run `git stash drop`. The notice names the stash. Heres has no stash list | A stash view |
| Commits that only another worktree's detached HEAD holds | Counted as left behind, so the sheet may warn about commits that aren't lost | False alarms in practice: add the other worktrees' HEADs to `--not` |
| Labels' Switch and Pull | The page reads `tracks` for that one branch before the menu opens, which takes milliseconds. If the read fails, the menu offers Switch without Switch and Pull | — |
| Shortcuts | ⌘B and ⇧⌘N, as in GitHub Desktop. Both are free in Heres | — |

## Risk and rollback

- **Read-only guarantee:** narrowed on purpose.
  - **New writes:**
    - Switch writes HEAD, the index and the working files that differ between the branches.
    - Creating a branch writes its ref, plus tracking config for a remote branch.
    - Bring Changes writes `refs/stash` and objects. It empties the working tree of changes, then restores them.
  - Each runs only from a button, a menu command or a sheet's button.
  - Reads stay read-only, and tests pin which builders write.
- **Your work:**
  - **A plain switch never overwrites changes:** git refuses.
  - **Bring Changes moves your changes through a stash.** If the app quits, or the 5-minute timeout kills git between the stash and its apply, the changes stay in the stash, listed by `git stash list`. Conflicts leave markers in the files, and the stash keeps a copy.
  - **Switching under an agent** changes its files. A sheet warns first.
  - **Commits a detached HEAD leaves behind:** a sheet warns first, and the reflog still reaches them.
- **Concurrency:**
  - A terminal git holding `index.lock` makes the action fail with git's message.
  - A stash made in another worktree in the meantime is harmless: the apply goes by hash, and the drop looks the entry up by hash.
- **Hooks:** a post-checkout hook that hangs is killed at the timeout.
- **Stored preferences:** none new.
- **Fixtures:** the scripted repo gains refs and tracking config, so `refs` replies list more branches. Existing hashes stay. Tests that count branches update their expectations without being weakened.
- **Rollback:** revert the steps' pull requests in reverse order. Nothing persists beyond what the switches wrote. A stash kept after a conflict stays until you drop it.

## Step index

Expected size: about 2,800 lines including tests. That's a high workload, comparable to `worktree-overview`.

| # | Step | Depends on | Verified by |
|---|---|---|---|
| 1 | GitCore and bridge:<br>• the `tracks` read<br>• the `switchBranch` flow (local, remote and new targets; checks; left-behind count; Bring Changes; Switch and Pull) and `createBranch`<br>• the bridge requests and replies<br>• the app's sheets<br>• the boundary rule in `CLAUDE.md` and the testing note | — | `swift test`: builders and their `writes`, request decoding and replies, and integration on temporary repos with a local remote:<br>• carry, block, Bring Changes clean and conflicting, untracked collision<br>• another worktree, merge in progress, failing hook<br>• a foreign stash meanwhile, nothing to stash<br>• remote checkout, name taken<br>• detached left-behind, Switch and Pull, `createBranch`<br>• moved HEAD and moved target |
| 2 | The switcher:<br>• `tracks` parsing<br>• the pure branches module (rows, filter, availability, notices)<br>• the footer button and popover<br>• the switch flow and busy state on the page<br>• the mock bridge<br>• the scripted repo's branches and the re-recorded fixtures | 1 | `node --test` (parse, branches, sync, bridge mock); `swift run make-fixtures`; mock-mode review on `scripted.json`; a launch, asked first, on a scratch clone:<br>• switch, carried changes<br>• Bring Changes, clean and conflicting<br>• a remote branch, Switch and Pull<br>• the agent sheet, another worktree's branch |
| 3 | Label menus (Switch, Switch and Pull, Check Out), Repository › Switch Branch… (⌘B), and the README and `docs/cli.md` for switching | 2 | `node --test` (menus); mock-mode review on `scripted.json`; a launch, asked first, to check the label menus and ⌘B |
| 4 | New Branch: the dialog and its name rules, the commit menu's New Branch from Here…, the popover's New Branch…, Repository › New Branch… (⇧⌘N), docs | 3 | `node --test` (name rules, dialog states, menus); mock-mode review on `scripted.json`; a launch, asked first, to create a branch with and without switching |

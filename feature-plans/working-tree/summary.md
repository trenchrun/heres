# Uncommitted changes — plan summary

## Goal

Show a repo's uncommitted changes in Heres and keep them current as files change, for example to watch an agent's work in progress. `heres diff` opens them from a terminal.

## Scope

- **What the uncommitted changes are:** staged, unstaged and untracked changes against HEAD, shown as one set: each file once, compared between HEAD and the working tree. In a repo without commits, against the empty tree.
  - Ignored files aren't listed.
  - A conflicted file shows HEAD against the working tree, conflict markers included, and is flagged as conflicted.
  - A submodule shows when its checked-out commit differs from HEAD's, in today's submodule state. Changes inside it don't show.
  - A file moved without `git mv` shows as a deletion and an untracked file, as `git status` shows it.
  - A repository inside the working tree that isn't a submodule shows as one untracked entry, without a diff.
- **The mode:** a toolbar toggle, Uncommitted, showing the number of changed files, and View ▸ Toggle Uncommitted Changes (⌘U).
  - While it's on, the details, files and diff panes show the uncommitted changes. The log is unchanged; its selected commit is drawn as inactive.
  - Details: what the changes are compared with (HEAD's short hash and branch, or no commits yet), and how many files changed, how many are untracked and how many conflicted.
  - Files: the tree as for a commit, without a parent selector. Untracked files show "untracked" in place of line counts; conflicted files show the status U.
  - Diff: as for a commit, unified or side by side, with the same states (binary, LFS, mode only, large, empty). The new side's size is the file's size on disk.
  - It turns off with the toggle, with ⌘U, or when the user chooses a commit in the log by click or key, which then shows that commit. Turning it off with the toggle shows the log's selected commit again.
  - With no changes it stays on, says "No uncommitted changes", and fills as changes appear.
  - When the changes can't be read, the toggle shows a warning whose tooltip is git's message, and the files pane shows the message while the mode is on.
- **Live refresh:**
  - A change to a file in the working tree, or to the index, refreshes the count and, while the mode is on, the panes: 300 ms after the last change, and at least every 2 seconds while changes continue.
  - A change of refs, window focus and ⌘R refresh them too.
  - The selected file stays selected while it has changes. Its diff redraws only when it changed, keeping its scroll position and a large diff the user has shown.
- **Follow HEAD:** while it's on, a commit that moves HEAD selects that commit and turns the mode off, as Follow HEAD does today. When uncommitted changes appear while HEAD is the selected commit, the mode turns on.
- **Selection and Send:** in the mode, the selection report and a Send carry `uncommitted: true`, `commit: null` and `parent`: the HEAD commit they're compared with, or `"empty"`. Line numbers: `new` in the working tree, `old` in HEAD. `uncommitted` is false for a commit.
- **`heres diff [--file <path>] [--lines <n>[-<m>]] [--side old|new] [--background]`** opens the current directory's repo in the mode, selecting the file and its lines when given.
  - `--lines` requires `--file`; `--side` requires `--lines`. It takes no other arguments. A folder named `diff` opens as `heres ./diff`.
  - It hands the app `heres://open?repo=…&uncommitted=1[&file=…][&lines=…][&side=old|new][&background=1]`. `uncommitted` and `commit` exclude each other.
  - The window says when there are no uncommitted changes, when the file has none, and when the lines aren't all in its diff.
- **Skill and docs:** the skill gains a section on `heres diff` and the `uncommitted` field. README and `CLAUDE.md` are updated. Approving this plan approves the `CLAUDE.md` edits its steps list.

## Out of scope

- Ranges, and comparing the working tree with another revision: `range-review`, which gives `heres diff` its revision arguments.
- Links to the uncommitted changes: `heres link` stays commit-only. A link would select line numbers in the working tree as it is when clicked, so it selects different lines once the file changes.
- Staged and unstaged changes as separate sets. Staging, discarding or any other write.
- Line counts for untracked files.
- Detecting a move done without `git mv` as a rename.
- Changes inside submodules.
- `-C <path>` for `heres diff`.
- Remembering the mode across windows or launches.
- A Download button for uncommitted changes in a partial clone.

## Approach

1. **Reads that never touch the index.** Verified on Apple git 2.39.5 in a scratch repo with every kind of change, a touched but unchanged file, a conflict and an unborn HEAD:
   - `status --porcelain=v2 -z --untracked-files=all --ignore-submodules=dirty --no-renames` lists the changed paths. With `GIT_OPTIONAL_LOCKS=0`, which the runner sets (`Sources/GitCore/GitRunner.swift:20`), it refreshes the index in memory without locking or writing it, so a touched file with unchanged content isn't listed.
   - `diff-index <head> -r -z -M -C --raw --numstat` gives each change's status, modes, HEAD blob, rename and line counts, and `diff-index -p <head> -- [<old path>] <path>` a file's patch. Plumbing never refreshes the index. `git diff` against the working tree rewrote `.git/index` even with `GIT_OPTIONAL_LOCKS=0`, so it is never used for the working tree.
   - `diff-index --raw` also lists a touched but unchanged file, without a numstat entry. The list keeps diff-index's entries for the paths status lists, then adds status's untracked paths.
   - A conflicted file comes out of diff-index as a modification against HEAD, markers included. Status flags it with a `u` entry.
   - Untracked files diff with `diff --no-index -- /dev/null <path>`. It exits 1 both for a difference and for a file it can't read, and only its empty output tells the second apart.
   - `status` and `diff-index` join GitCore's allowed subcommands. The requests run with transports disallowed, like every read.
2. **Filters.** Reading working-tree content runs the clean filters the repo configures, as git does. The exception is Git LFS's filter:
   - Diffs and line counts turn it off with `-c filter.lfs.process= -c filter.lfs.clean= -c filter.lfs.required=false`. In a scratch repo, `git-lfs clean` stored the file it cleaned in `.git/lfs/objects` on each diff of a changed LFS file. With the filter off, an LFS file diffs as binary, and the page shows it as an LFS object: the size in HEAD's pointer, then the file's size on disk.
   - Status keeps the filter, so a touched but unchanged LFS file isn't listed. Status cleans only a file whose timestamp moved but whose size didn't. When such a file's content changed, git-lfs stores that version, as `git status` in a terminal does (verified).
3. **The new side read from disk.** The binary and LFS states need the working file's size, and an LFS pointer left unsmudged needs its content. The diff requests also return the file's size and, up to 1 KB, its content, read by GitCore without git. A path through a symlinked folder, or one that isn't a regular file, reads as absent. `RepoPath` rejects `.`, `..` and empty components.
4. **Bridge contract.**
   - `uncommitted` → `{head, status, diffIndex}`. `head` is `rev-parse -q --verify HEAD`'s output, empty in an unborn repo, where diff-index compares with the empty tree.
   - `uncommittedDiff {parent, path, oldPath?}`, with `parent` the compared HEAD or `"empty"`, and `untrackedDiff {path}` → `{diff, working}`. `working` is empty when the file is absent or not a regular file; otherwise it is the size in bytes and a newline, followed by the content when the size is at most 1 KB.
   - `takeNavigation` returns `{uncommitted: true, file?, lines?}` for an uncommitted target.
   - Events: `worktree` (working tree or index changed) and the command `toggleUncommitted`.
5. **Page.** Pure modules hold the logic: `parseUncommitted` merges status and diff-index, `parseWorking` reads the working side, classification takes the working side for the new one, and `uncommitted.js` decides Follow HEAD's step and the details summary. The mode is page state. Its count loads on every refresh and `worktree` event, even while the mode is off. The log view gains an inactive selection, and a callback when the user chooses a row, so that a reload of the log never turns the mode off by itself.
6. **App.** FSEvents also watches the work tree root. GitCore's pure event filter sorts each path into a refs change (today's rule), a working-tree change (under the root outside the git dirs, or `<git dir>/index`), or neither. `OpenTarget` gains `uncommitted`.
7. **Fixtures.** `ScriptedRepo` ends with a dirty working tree holding each kind of change, recorded by `make-fixtures`. The commit fixtures don't read the working tree, so they don't change.

## Dependencies

None new. Swift 6.1.2, Node 24, macOS 14. git ≥ 2.31 at runtime (unchanged): `status --porcelain=v2` dates from 2.11 and `--no-renames` from 2.18. Tests use a stand-in filter driver named `lfs`, not git-lfs.

## Open questions and defaults

| Question | Default, and why | What would change it |
|---|---|---|
| Selecting a file from the CLI | `--file <path>`, as `heres --commit` does: `--lines` attaches to it, and agents already use it | — |
| Naming the repo in `heres diff` | The current directory only, as `git diff`. Agents run it from the repo | Needing it from elsewhere: add `-C <path>` |
| Line counts for untracked files | Not shown; the row says "untracked". Counting takes one git process per file, about 10 ms each (measured), on every refresh | Wanting counts: add them for up to a few dozen files |
| Refresh pacing | 300 ms after the last change, as the refs watcher, and at least every 2 seconds while changes continue, so a long build into ignored folders runs status every 2 seconds rather than continuously | Large repos where status is slow: lengthen the interval, or skip events under ignored folders with `check-ignore` |
| The mode's shortcut | ⌘U, unused in Heres' menus | A conflict found at launch |
| Turning the mode off with the toggle | Shows the log's selected commit, which the mode kept | — |
| Large or binary untracked files | As for commits: binary with its size on disk, the Show diff gate past 3,000 lines or 1 MB, and git's output limit past 20 MB | — |
| Conflicts | HEAD against the working tree with the markers, flagged U, during a merge, rebase or cherry-pick alike | Wanting the two sides of a conflict separately |
| Follow HEAD when a commit lands while uncommitted changes remain | Selects the commit; the mode turns on again only when changes go from none to some | Users expecting the mode to come back after every commit |
| Several windows' modes | Each window has its own mode, off when it opens | — |

## Risk and rollback

- **Read-only guarantee:** `.git/index` is never written or locked. Status runs with `GIT_OPTIONAL_LOCKS=0`; diffs use `diff-index` and `diff --no-index`, never `git diff` against the working tree. Integration tests check that each new request leaves `.git/index` byte-identical, with an unchanged timestamp and no `index.lock`.
- **Filters run:** clean filters run on working-tree files, as with git. A filter with side effects other than Git LFS's would show them. Git LFS writes only in status's case above.
- **Cost:** each refresh runs `rev-parse`, `status` and `diff-index`, about 30 ms in a small repo (each git process took about 10 ms in a scratch repo), more in large ones. FSEvents on the whole work tree also reports builds writing to ignored folders. The 2-second floor bounds that. A status past 20 seconds shows as the toggle's warning.
- **Many untracked files:** an unignored folder with thousands of files lists every one, and the files pane redraws each time the list changes.
- **One refresh out of step:** a commit landing between `rev-parse HEAD` and `status` can mismatch the list for one refresh. The refs event that follows corrects it.
- **⌘U with the search field focused:** checked at launch in step 4. If the field swallows it, the page handles it as it handles ⌘↩.
- **Version skew:**
  - An older app opening `uncommitted=1` shows its "not a parameter this version of Heres supports" alert.
  - An older `heres` treats `heres diff` as a folder named `diff` and fails with "isn't in a Git repository".
  - The selection file stays version 1: older readers ignore `uncommitted`.
- **Skill ahead of the command:** the skill links into the checkout. Run `scripts/install.sh` after merging.
- **Stored state:** none new.
- **Rollback:** revert the steps' commits. Nothing to migrate. The only data left behind is git-lfs objects that status stored, which `git lfs prune` removes.

## Step index

Expected size: about 2,000 lines including tests.

| # | Step | Depends on | Verified by |
|---|---|---|---|
| 1 | GitCore reads: the `status` and `diff-index` subcommands, the `uncommitted`, `uncommittedDiff` and `untrackedDiff` requests, the LFS filter off for diffs, the working file's size and content, `RepoPath` components, bridge decoding, RepoBuilder helpers, the `CLAUDE.md` rule and the `tdd` skill's boundary item | — | `swift test`: argument building, decoding and rejections; integration on temporary repos: each kind of change, a conflict, an unborn HEAD, a touched file left out, `.git/index` untouched, a stand-in `lfs` filter never run by diffs, a vanished untracked file, a symlinked folder |
| 2 | The page's data: a dirty working tree in `ScriptedRepo` and its fixtures, `parseUncommitted`, `parseWorking`, classification with the working side, `uncommitted.js`, the mock bridge's `?clean` and `?uncommittedError` | 1 | `swift run make-fixtures` (commit fixtures unchanged); `node --test` |
| 3 | The mode in the page: the toolbar toggle and count, the details, files and diff panes, redraws that keep the selection and scroll, the inactive log selection, Follow HEAD, the `worktree` event, and the report and Send with `uncommitted` (`SelectionReport` in Swift) | 2 | `node --test`; `swift test` (report coding and validation); mock-mode review in Safari of each state |
| 4 | The app: the work tree watcher and its `worktree` event, View ▸ Toggle Uncommitted Changes, `uncommitted` in `heres://open` and `takeNavigation`, opening the mode on a target in the page, the mock bridge's `navigate=uncommitted` | 3 | `swift test` (event filter, URL reading and rejections, navigation reply); `node --test`; mock-mode review of `?navigate=uncommitted`; launches, asked first, on a scratch repo |
| 5 | `heres diff`, the skill and docs: parsing, help and the target in the CLI, the skill section, README and `CLAUDE.md` commands | 4 | `swift test` (parsing and errors); a launch, asked first, of `heres diff --file … --lines …`; skill review |

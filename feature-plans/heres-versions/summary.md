# Heres' versions — plan summary

## Goal

Heres keeps versions of a folder on its own, for agents that don't commit and for people who edit by hand. When the files settle, or when a Claude Code session's turn ends, Heres records the folder as a git commit under `refs/heres/`. It does this without touching the branch, the index or the files. The timeline shows these versions beside commits, and Get this version back and Save a copy work on them.

A folder without git gets the same history. It is a git repository whose git folder lives in Heres' Application Support folder, so the folder itself doesn't change. **Start tracking this folder** turns such a folder into a git repository and brings its versions along.

Everything stays git: the versions are ordinary commits made by git's own commands, readable with `git log`, `git show` and `git diff`.

This is step 3, `heres-versions`, of [the roadmap's Modes](../../docs/modes-roadmap.md#order). It settles the roadmap's two open questions: how files settle, and how long versions are kept. It builds on:

- [`modes`](../modes/summary.md): the catalog, `modes.json` and Settings;
- [`timeline`](../timeline/summary.md): the timeline's layout, cards, unsaved cards and plain words;
- [`rendered-changes`](../rendered-changes/summary.md): the changes summary;
- [`version-actions`](../version-actions/summary.md): Get back, its Undo, and Save a copy;
- [`agent-status`](../agent-status/summary.md): the session records, from which Heres learns that a turn ended.

## Scope

- **Branch.** Planned, run and landed on `modes`, like every Modes plan.
- **A tool, Heres' versions (`keptVersions`).** It is a switch in the Working state region, after Unsaved changes, on in Product mode and off in Engineering mode.
  - While it's on, the window shows Heres' versions in the timeline and offers to keep versions of the folder.
  - While it's off, recording goes on in folders that keep versions, and the window shows none of them. A folder without git shows its versions whatever the tool's state, since it has no other history.
- **Per folder.** Heres keeps versions only of the folders the user turned it on for.
  - **A git repository** is turned on with Repository ▸ Keep Versions of This Folder, a checkable item, or from the unsaved card's menu. The setting covers all of the repository's worktrees.
    - Turning it on shows a sheet first. It says that Heres will save a version in the folder's `.git` whenever the files settle, without changing the files, the index or the branch.
    - Turning it off shows a sheet too. It says that Heres stops, and deletes the versions it kept. Versions saved by the user or an agent stay.
  - **A folder without git** is turned on when it's opened. Turning it off deletes its history, after a sheet, and closes its window.
  - A repository's setting is stored in `versions.json` in Heres' Application Support folder, which only the app writes. A folder without git keeps versions exactly while its history exists.
- **When Heres records.** Only the app records, for every worktree of each kept folder, while Heres runs, whether or not a window is open:
  - **Settled:** 1 minute after the last file change.
  - **Continuing:** at least every 10 minutes while changes go on.
  - **Turn:** when a Claude Code session working in the worktree leaves the working state, as its session record shows. While a session works there, settled and continuing versions wait for the turn to end.
  - **Opened:** once at launch, and once when a folder is turned on, when its files differ from its newest version.
  - **Not while an action runs.** A worktree isn't recorded while its window runs an action (Switch, Pull, Get back, Clean Up). It's recorded after the action when the files changed.
  - **No empty versions.** A version identical to the one it compares with isn't recorded.
- **What a version holds.** The worktree's files as `git add --all` would take them:
  - tracked files and untracked files that aren't ignored, through the repository's filters (Git LFS's clean filter included);
  - except untracked files over 50 MB, which are left out, and counted in the version's record.
- **Who made it.**
  - "Claude" when the version records a turn, or when a Claude Code session worked in the worktree since the previous version.
  - Otherwise "Heres", in both vocabularies.
- **Retention.** After each recording, Heres deletes the repository's versions that the rule doesn't keep:
  - every version from the last 24 hours;
  - the newest version of each hour for 7 days;
  - the newest version of each day for 90 days;
  - nothing older.

  The rule applies per folder, removed worktrees' versions included.
- **The timeline** shows each version as a card:
  - **Where:** in its folder's track, right above the commit it was recorded on. A folder without git, and a repository without commits, show their versions on the folder's track, newest first.
  - **The card:** who made it, when, and a summary of what changed since the version before, such as "index.html and 2 other files changed".
  - **Selecting it** shows what changed since the version it compares with: the folder's version recorded just before it, when that one was recorded on the same commit; else the commit it was recorded on; else nothing (an empty tree). Recording compares by the same rule.
  - **The timeline card** adds why Heres recorded the version and the large files it left out.
- **Changes not saved as a version yet.** The shown folder's unsaved card compares with its newest version recorded on its current commit, when there is one, else with that commit. Other folders' counts stay against their commit.
- **Get this version back and Save a copy** work on Heres' versions as on commits.
  - In a git repository with commits, Get back works as today, stash and Undo included.
  - In a folder without git or a repository without commits:
    - Get back records a version first when the files changed since the newest one, restores the chosen version, and records the result.
    - Undo restores the version recorded before, while the files are still the restored ones.
    - Nothing is stashed.
- **Folders without git.**
  - **Opening one** asks first. The question names the folder and offers:
    - Keep Versions, which says the history goes into Heres' own folder and the folder doesn't change;
    - Start Tracking with Git…;
    - Cancel.
  - **Too big.** Heres refuses a folder with more than 20,000 files or 2 GB of files it would keep, and says so.
  - **Its window:**
    - shows the timeline whatever the History choice;
    - hides the tools that need branches, remotes or worktrees: the branch popover, Fetch, Pull, Get latest, Switch, New Branch, Clean Up, the worktree switcher, Drafts and Ranges;
    - keeps what changed, comments, reviews, notes, the agent's status, Get back and Save a copy.
  - **Repository ▸ Start Tracking This Folder…** is in the window's menu, and Stop Keeping Versions… replaces Keep Versions of This Folder there.
  - **Agents.** The `heres` command, the hook and the MCP server find the history from the folder or any folder inside it, so the agent's status, Sends and reviews work there.
  - **Ignored files.** The history ignores the files the folder's `.gitignore` names, and `.DS_Store`, Office's `~$*` lock files and LibreOffice's `.~lock.*#`.
- **Start tracking this folder.**
  - It asks first, in a sheet saying that a hidden `.git` folder will be created in the folder.
  - It runs `git init` on the user's `init.defaultBranch`, else `main`.
  - It fetches the history's versions into the new repository, then deletes the history in Application Support.
  - The window then shows the folder as a repository without commits, with its versions, and keeps versions of it.
- **Failures** of recording or retention show in the folder's window as a notice naming the folder and git's message. A failure while no window is open shows when one opens.
- **Mock mode.** The `website` fixture set gains Heres' versions: on the main folder, and in the agent's worktree before its first commit. A new `folder` set is a folder without git, holding chapters and an image. `?keptVersions=off` shows a repository that doesn't keep versions, `?keptVersionsFailure` a recording failure, and `?getBackReply=kept` Get back without commits.
- **Docs:**
  - README: Heres' versions and folders without git;
  - `docs/settings.md`: the tool, and `versions.json`;
  - `docs/development.md`: the fixture sets and mock parameters;
  - `docs/modes-roadmap.md`: Versions with the settle rule and retention, Open without the two settled questions;
  - `CLAUDE.md`: the Architecture lines, and the rules' automatic writes, programs and action builders. Approving this plan approves those `CLAUDE.md` edits;
  - `.claude/skill-notes/tdd.md`: the read-only boundary's list of action builders.

## Out of scope

- **The hook recording versions.** Only the app records, so nothing is recorded while Heres isn't running, and launch catches up.
- **Heres' versions in the lane graph.** Engineering mode sees them by choosing the timeline.
- **More management in Settings:** a list of kept folders with their storage, deleting histories whose folder is gone, and changing the retention or the settle time.
- **Following a folder without git that moves or is renamed.** Its history is matched by path, so the folder opens as new.
- Pushing versions, or keeping them in any other place than `refs/heres/` or a history in Application Support.
- Running `git gc` in the user's repositories.
- Agents reading or writing Heres' versions through the CLI or MCP.
- A first commit from Start tracking, and setting a git identity.
- Copy as message, and agents outside Claude Code: `agents-outside-cli`.

## Approach

- **Recording, in GitCore** (`KeptVersions.swift`). It uses git plumbing with a temporary index, so the user's index, HEAD, branch and files never change:
  1. Copy the worktree's index into a temporary file outside the repository, or start empty without one.
  2. List the untracked files with `status` on that index, and leave out those over 50 MB.
  3. `add --all` into the temporary index, with hooks, the split index and the embedded-repository advice off. Large files are left out with `:(exclude,literal)` pathspecs.
  4. `write-tree`.
  5. Compare with the tree of the version it compares with. When they are equal, stop.
  6. `diff-tree --name-status` against that tree, for the record.
  7. `commit-tree --no-gpg-sign` with HEAD as parent (none while HEAD is unborn), author and committer `Heres <versions@heres.invalid>`, and the recording time as both dates.
  8. `update-ref` creating `refs/heres/versions/<folder id>/<hash>`, refusing an existing ref.
  9. Delete the temporary index.
- **The version's message:**
  - the subject `Version kept by Heres`;
  - a body of one JSON line: the folder's path, the trigger, the agent or null, up to 50 changes as status and path, the number of changes beyond those, and the number of large files left out.

  The page parses it. Parsing lives in JS.
- **A version per ref,** with HEAD as parent. Deleting old ones frees their objects without changing the hashes that comments and links keep. The folder id is the 64-bit FNV-1a hash of the folder's resolved path as 16 hex digits, which GitCore computes without Darwin-only frameworks.
- **Histories of folders without git** (`FolderHistory.swift`):
  - Each is a git repository at `Versions/<folder id>.git` in Application Support, made by `git init` with `GIT_DIR` there and `GIT_WORK_TREE` on the folder, which writes `core.worktree` into its config.
  - Its commands run with `GIT_DIR` set.
  - It keeps its own index, as the newest version's tree, and HEAD detached at the newest version, so the existing uncommitted requests and Get back work in it unchanged.
  - After retention deletes versions there, Heres runs `git gc --auto` with `gc.pruneExpire=now`.
- **Listing and retention.**
  - The `versions` read request lists `refs/heres/versions/` with `for-each-ref`.
  - Retention is a pure GitCore rule over each folder's versions. GitCore reads the list itself, as it reads the repo info.
  - Deletion is `update-ref --stdin`, each line naming the hash it deletes.
- **The app's `VersionKeeper`:**
  - It watches each kept folder's worktrees with `RepoWatcher` and keeps the timers.
  - It hears turns from `AgentStatusStore`.
  - It records through GitCore, one repository at a time, and runs retention after each version.
- **Pure modules:**
  - `kept-versions.js` parses the reply and builds each version's summary.
  - `timeline.js` places the versions by the rule below.
  - Versions join `state.byHash` as entries whose parent is the version they compare with, so selecting, details, changes and menus work as for commits.
- **The timeline's placement rule:**
  1. A version whose commit has a shown card goes in the rows right above that card. Versions above the same card are ordered newest first.
  2. Its track is its folder's track when that track holds the commit's card or starts from it. Otherwise it's the track of the commit's card.
  3. A version whose commit is inside a collapsed combined draft shows when that draft expands. A version whose commit isn't shown is left out, unless it's the target, which shows pinned as a commit target does.
  4. A version without a commit goes on its folder's track, newest first, after the unsaved cards.
  5. Unsaved cards stay first.

## Dependencies

None added. Swift 6.4.2 (tools 6.0, Swift 6 language mode), Node 24, macOS 14, and git ≥ 2.36 at runtime, unchanged.

**git facts,** checked on git 2.54 in a scratchpad:

- **The temporary index.**
  - With `GIT_INDEX_FILE` on a copy, `add --all` and `write-tree` leave `.git/index` unchanged and leave no lock or file in `.git`. They only write objects.
  - `add` runs the `post-index-change` hook, which `-c core.hooksPath=/dev/null` turns off.
  - `add` stages an untracked embedded repository as a gitlink and exits 0, with advice on stderr.
  - On an unborn repository, `GIT_INDEX_FILE` naming a missing file starts from an empty index.
- **`commit-tree`** doesn't sign even with `commit.gpgSign=true`; `--no-gpg-sign` makes that explicit. It takes its dates from `GIT_AUTHOR_DATE` and `GIT_COMMITTER_DATE`, and its identity from `-c user.name`/`-c user.email`.
- **Refs.**
  - `update-ref <ref> <new> ""` fails when the ref exists.
  - `update-ref --stdin` deletes several refs at once.
  - `log --branches --remotes --tags HEAD` doesn't list `refs/heres/`, but `rev-list --all` does. `--exclude='refs/heres/*' --all` leaves them out.
- **Pathspecs.** `:(exclude,literal)<path>` works only without `--literal-pathspecs`.
- **A private git dir.**
  - `git init` with `GIT_DIR` and `GIT_WORK_TREE` creates the git dir with `core.worktree` and writes nothing in the folder.
  - `status`, `add`, `restore`, `diff-tree` and `.gitignore` work with `GIT_DIR` alone.
  - `restore --source=<old> --staged --worktree -- .` removes the files the old version lacks.
- **Moving a history into the folder.** `git init --initial-branch=main` (git 2.28), then `fetch --no-tags --no-write-fetch-head --no-auto-maintenance <history> 'refs/heres/*:refs/heres/*'` with `GIT_ALLOW_PROTOCOL=file`, moves the versions into the new repository.
- **`GitRunner`** removes inherited `GIT_*` variables. Commands gain their own environment (`GIT_INDEX_FILE` and the dates), and a runner for a history sets `GIT_DIR`.

## Open questions and defaults

| Question | Default, and why | What would change it |
|---|---|---|
| Where it's turned on | Per folder, offered while the tool is on (chosen) | — |
| When files have settled | 1 minute without changes, at least every 10 minutes while they continue, and at each Claude Code turn's end, with settled versions waiting while a session works (chosen) | Too many or too few versions in use |
| Who records | The app only, catching up at launch (chosen) | Users quitting Heres while agents work: the hook records too |
| Retention | Thinned: 24 hours whole, hourly for 7 days, daily for 90 days (chosen) | Users needing older versions, or storage complaints |
| Start tracking | `git init`, versions carried over, the history deleted, no first commit (chosen) | — |
| Large untracked files | Left out over 50 MB, counted in the version's record | Users missing files from versions |
| Folders too big for a history | Refused over 20,000 files or 2 GB of files kept | Writers' folders hitting the limit |
| Other folders' unsaved counts | Against their commit, from the worktree overview, which doesn't read versions | Counts confusing users: the overview reads versions too |
| Get back in a git repository with commits | Unchanged: stash and Undo, on versions as on commits | — |
| Undo after a version is recorded on top of a Get back, in a folder without git | Refused while the files differ from what Get back left; the earlier files are the version recorded before it, in the timeline | — |
| Files that iCloud keeps only online, in a folder without git | Downloaded by the first version, as any program reading them would | Users on small disks: skip them |
| Turning off | Deletes the versions Heres kept, after a sheet | Users wanting to pause without deleting |

## Risk and rollback

- **Blast radius:**
  - GitCore's commands and runner;
  - the app's launch and a new background recorder;
  - the timeline's layout and cards;
  - the unsaved card's comparison;
  - Get back in folders without commits;
  - opening a folder that isn't a repository;
  - the CLI's repository lookup;
  - a new file and folder in Application Support.
- **Read-only guarantee:**
  - Requests stay read-only. The new `versions` request reads refs.
  - The new writing commands are action builders: `add`, `write-tree`, `commit-tree`, `update-ref`, `init`, `fetch` from a history, and `gc` in a history. The tests of the read-only boundary list them.
- **New automatic writes,** only in folders the user turned on:
  - **in a repository's `.git`:** objects, Git LFS's objects through its clean filter, and refs under `refs/heres/versions/`;
  - **in Application Support:** histories of folders without git, and the temporary index, which is deleted after each recording.

  The working files, the index, HEAD and branches of a repository never change from recording.
- **Explicit writes:**
  - Start tracking runs `git init` in the folder and fetches into it.
  - Turning off deletes refs, or a history.
- **Stored data:**
  - `versions.json` is new.
  - `modes.json` gains the `keptVersions` tool's key, which older versions keep and ignore.
  - Histories are new folders under `Versions/`.
- **What could break:**
  - **Other git tools.** `git log --all`, `gitk --all` and clients that show every ref list Heres' versions, and `git push --mirror` pushes them. The sheet that turns versions on says so, and turning off deletes them.
  - **Disk use.** Each version writes the blobs of changed files. Retention bounds the count, and git's own `gc --auto` prunes the user's repository two weeks after a version is deleted. Large untracked files are left out.
  - **Performance.** `add --all` on a copied index re-reads only the files whose stat changed. A first version, or a history's first, reads every file, under the action timeout of 300 s. A timeout is a failure the window shows.
  - **Concurrent git.** Recording takes no lock on the user's index. Objects are written before the ref that keeps them, and git's prune keeps fresh objects for two weeks.
  - **Half-done states.** Recording waits while the window runs an action. An agent's `git checkout` while Heres records can give a version of a mixed tree, which the next version replaces.
  - **Comments on deleted versions.** A comment or link on a version deleted by retention opens as a commit that no longer exists. The existing error shows.
  - **Engineering parity.** The tool is off in Engineering mode, the lane graph never shows versions, and `hasCommits` keeps counting commits only.
- **Rollback:**
  - Revert the steps' commits on `modes`, or don't merge `modes`.
  - Remove versions from a repository with `git for-each-ref --format='delete %(refname)' refs/heres/ | git update-ref --stdin`.
  - Delete `versions.json` and the `Versions` folder in `~/Library/Application Support/io.github.trenchrun.heres/`.
  - A stored choice of the tool is ignored by a version without it.

## Step index

Expected size: about 4,800 lines including tests. A large plan: four steps in GitCore, one in the app's background, two for the timeline, two for folders without git, and one for Get back.

| # | Step | Depends on | Verified by |
|---|---|---|---|
| 1 | Recording in GitCore: commands with their own environment, the new action builders, `recordVersion` for a worktree with commits or unborn, large files left out, the message, the create-only ref; `anyCommit` without `refs/heres/`; `tdd.md`, `CLAUDE.md`'s rule and GitCore line | — | `swift test` (the arguments and the boundary; on temporary repos: the index, HEAD and files unchanged, untracked, ignored, large and embedded files, an unborn HEAD, an unchanged tree recording nothing, an existing ref refused, hooks not run) |
| 2 | Listing and retention: the `versions` request and bridge kind, `kept-versions.js`' parser and summary, the retention rule, pruning and deleting a repository's versions | 1 | `swift test` (the rule at each boundary, pruning on a temporary repo, the request's decoding); `node --test` (parsing, malformed records, summaries in both vocabularies) |
| 3 | Histories of folders without git: creating one with its excludes and size check, the runner's `GIT_DIR`, `GitClient.open` finding one from the folder or a folder inside it, `RepoInfo`'s `history`, recording there, `gc` after pruning, deleting one, Start tracking; the CLI's lookup; `CLAUDE.md` | 1, 2 | `swift test` (on temporary folders: nothing written in the folder, the size refusal, recording, uncommitted requests, the lookup from a subfolder, Start tracking's repository and versions, the history deleted; `heres review` in a folder with a history) |
| 4 | The switch: `versions.json` read and written, the `keptVersions` tool in the catalog, its Settings row, the recorded modes fixture; `docs/settings.md` | — | `swift test` (the file's reads, writes and refusals, the catalog and defaults); `node --test`; `swift run make-fixtures`; mock-mode review of `settings.html?mock` |
| 5 | The keeper in the app: `VersionKeeper` with its watchers and timers, turns from `AgentStatusStore`, launch and turn-on catch-up, waiting for actions, retention, failures; Keep Versions of This Folder with its sheets, the `keptVersions` and `setKeptVersions` requests and the `keptVersionsChanged` event; `CLAUDE.md`'s Heres line, `docs/modes-roadmap.md` | 2, 3, 4 | `swift test` (the keeper on a temporary repo with a test clock: settled, continuing, turn, opened, waiting for a session and an action, failures, retention; `AppWords`); `scripts/build.sh debug`; launch, asked first: turning on a scratch repository and seeing a version after an edit |
| 6 | The timeline's model: placement, comparisons, who and summary; versions in the `website` fixture set; `docs/development.md` | 2 | `node --test` (each placement rule on small cases and the fixture, comparisons, a repository without commits); `swift run make-fixtures` |
| 7 | The timeline's view: loading versions, version cards and the timeline card's version details, the unsaved card's comparison, the offer in the unsaved card's menu, the failure notice, the words, the mock's kinds; README, `docs/development.md` | 5, 6 | `node --test` (the words, the tool's controls, the unsaved base); mock-mode review of `?mock=website&mode=product`, with `?keptVersions=off`, and of Engineering mode |
| 8 | A folder without git's page: the `folder` fixture set, the window's hidden tools, the timeline whatever the choice, its menu items' page side; `docs/development.md` | 3, 7 | `node --test` (the tools a folder hides, the layout without commits); `swift run make-fixtures`; mock-mode review of `?mock=folder&mode=product` and `?mock=folder` in Engineering mode |
| 9 | Opening a folder without git: the question at open, the size refusal, Start Tracking This Folder… and Stop Keeping Versions… with their sheets; README, `docs/settings.md`, `CLAUDE.md` | 5, 8 | `swift test` (the open rule, `AppWords`, the keeper's histories); `scripts/build.sh debug`; launch, asked first: opening a scratch folder, an edit becoming a version, Start tracking |
| 10 | Get back without commits: recording before and after, restoring, Undo by the files, in a history and an unborn repository; the page's notices and trigger texts; `docs/development.md` | 3, 8 | `swift test` (on temporary folders: get back the whole folder and a file, Undo, Undo refused after changes, an unborn repository's index unchanged); `node --test`; mock-mode review of `?mock=folder&mode=product` with `?getBackReply=` |

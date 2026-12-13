# Version actions — plan summary

## Goal

The user gets an earlier version of their work back, or keeps a copy of it, without git. **Get this version back** writes the folder's files as they were in a version, or one file as it was. The result is changes not saved as a version yet, which the user or the agent then saves. Changes not saved as a version yet are set aside first, and **Undo** puts everything back as it was. **Save a copy** writes a version, as a zip of the whole folder, or one file, to a place the user picks, and changes nothing in the folder or its history.

This is step 2.6, `version-actions`, of [the roadmap's Modes](../../docs/modes-roadmap.md#order). It builds on:

- [`smart-checkout`](../smart-checkout/summary.md): the Switch action, its checks of what the page showed, its questions in sheets and Bring Changes' stash;
- [`modes`](../modes/summary.md): the catalog, `modes.json` and Settings;
- [`timeline`](../timeline/summary.md): the timeline card and the plain words;
- [`rendered-changes`](../rendered-changes/summary.md): the one scroll's section headers.

## Scope

- **Branch.** Planned, run and landed on `modes`, like every Modes plan.
- **Two tools**, in the Actions region after Clean Up. Both are on in Product mode and off in Engineering mode, and they act in either mode once on.

  | Tool | Id | Brings |
  |---|---|---|
  | Get this version back | `getBack` | Get back a version or a file, and Undo |
  | Save a copy | `saveCopy` | Save a version as a zip, or a file |

- **Where they show.** On a commit only: not on the changes not saved as a version yet, a range, or notes' and reviews' places.

  | Place | Get this version back | Save a copy |
  |---|---|---|
  | The timeline card | a "Get This Version Back…" button | a "Save a Copy…" button |
  | A commit's menu (log, timeline, details) | an item | an item |
  | A file's ⋯ button, in each diff header: the one scroll's sections and the diff pane | "Get This File Back" | "Save a Copy of This File…" |
  | A file's menu (file list, section header) | the same item | the same item |

  - The ⋯ button shows while either tool is on, and opens a menu with the file's items.
  - Texts in git terms: "Restore Files from This Commit…", "Save Commit as Zip…", "Restore This File", "Save This File…". Each vocabulary has its own entries, and Undo is "Undo" in both.
- **Get this version back: the whole folder.**
  - It asks in a sheet first, every time. The sheet names the version and the folder. It says that files change to how they were in the version and that changes not saved as a version yet are set aside, and it adds a line when a Claude Code session works in the folder. Its buttons are Get Back and Cancel.
  - The files git tracks become as they are in the version: changed, added, or removed when the version doesn't have them. Untracked files are set aside with the rest of the changes. Ignored files stay as they are.
  - The index matches the version too, so the result shows as changes against HEAD, staged, and Undo can tell what changed since.
  - HEAD and branches don't move, and nothing is committed.
- **Get this file back.**
  - The file becomes as it is in the version. A file the version deletes comes back as it was before the version, in the parent the page compares with.
  - It asks in a sheet only when a Claude Code session works in the folder or the file has changes not saved as a version yet. Otherwise it runs at once.
  - Only that path's changes are set aside. A renamed file's old path is left as it is.
  - It's offered for regular files and symbolic links, and not for submodules.
- **Setting aside.** Changes not saved as a version yet, untracked files included, go into a stash named "Heres: before getting back <short hash>", as Bring Changes stashes. Heres never drops that stash, except when Undo applies it. With no such changes, no stash is made.
- **Undo.**
  - After a successful Get back, the footer's notice says what happened and carries an Undo button. It stays until another notice replaces it, or until the window closes.
  - Undo makes the files the action touched as they are at HEAD again, then applies the stash and drops it.
  - Undo refuses, changing nothing, when HEAD moved or anything in the action's scope changed since: the index, the working files or the untracked files. Its notice then names the stash that holds the earlier changes.
  - When applying the stash conflicts, the stash is kept and the notice names it, as Bring Changes does.
- **Refusals,** each before anything changes, each with a notice that says why:
  - HEAD moved since the page read it, as Switch checks;
  - the folder's draft has no versions yet (an unborn HEAD);
  - the version would write where a git-ignored file is: the notice lists up to 5 paths;
  - a partial clone's missing objects that can't be fetched, or git's own errors.
- **Save a copy.**
  - **A version** goes into a zip through a Save panel. Its default name is `<folder>-<short hash>.zip`. The zip holds one folder named like the file, without `.zip`, holding the version's files as a checkout writes them: filters applied, Git LFS's included.
  - **A file** goes through a Save panel too, with the file's name as the default. It holds the file as a checkout writes it. A file the version deletes is saved as it was before. Only regular files are offered.
  - The panel starts where the last one ended. Cancelling changes nothing. When it's done, the notice names the saved file, with a Show in Finder button.
- **Busy state.** While either action runs, the other actions are blocked as Switch blocks them, and the notice says that it's running.
- **Mock mode.** The mock bridge answers the four requests. `?actionError=getBack|undoGetBack|saveCopy` makes them fail, and `?getBackReply=clean|stashed|cancelled` chooses Get back's reply.
- **Docs:**
  - `docs/settings.md`: the two tools;
  - `docs/development.md`: the mock parameters;
  - README: getting a version back and saving a copy;
  - `CLAUDE.md`: Architecture's GitCore and Heres lines and the rule's list of user actions. Approving this plan approves those edits;
  - `.claude/skill-notes/tdd.md`: the read-only boundary's list of action builders.

## Out of scope

- Heres' own versions, and getting them back: `heres-versions`.
- A list of Heres' stashes, or a way to get a set-aside stash back other than Undo. Engineering users have `git stash list`.
- Committing the restored files. The agent's commit instructions, `agent-commits`, cover saving them as a version.
- Getting back a range's or the uncommitted changes' files, or several files at once.
- Undo that survives the window closing, or more than the latest Get back.
- Menu bar commands and keys for the actions.
- Saving a version as a folder, or in another format than zip.
- Submodules' contents. A version's submodule entries change in the index as git restores them, and their folders don't.
- Getting a version back into another worktree than the one the page shows.
- Agents getting versions back: no CLI or MCP command.

## Approach

- **GitCore** gains the actions in a new `VersionActions.swift`: `getBack`, `undoGetBack`, `saveArchive` and `saveFile`, with their typed requests and results. The commands are new action builders in `GitCommand`:
  - `git restore --source=<commit> --staged --worktree`, in git's default no-overlay mode, on `.` from the worktree's top level or on one path;
  - `git stash push --include-untracked`, with the path for one file;
  - `git archive --format=zip --prefix=<name>/ --output=<file> <commit>`;
  - `git cat-file --filters <commit>:<path>`, its stdout streamed to the chosen file by a new `GitRunner` method with no output limit;
  - `git ls-files --others --ignored --exclude-standard --directory -z` for ignored paths, and `git status --porcelain=v2 -z --untracked-files=all` for Undo's check.

  Like Download, they are writing commands. They run with transports allowed, so a partial clone fetches missing objects from its promisor remote, and Git LFS's filter runs.
- **Undo's ledger.** `getBack` returns an `UndoGetBack` value: the HEAD, the scope, the status after the action, and the stash. The bridge keeps the latest one per window, under an id it gives the page. The page sends only the id, so no page input names a stash.
- **The bridge and the app.** `Bridge.swift` asks the sheets as Switch's questions are asked, shows the Save panel as a sheet, and keeps the ledger. `AppWords` holds the sheets' texts in both vocabularies.
- **Pure modules:**
  - `version-actions.js` decides what an action applies to: the source of a file (its version, or the parent for a deletion), whether a file is offered, the default names, and the notices. When Get back asks first is GitCore's rule, since it reads the scope's status.
  - `menus.js` adds the items, and `tools.js` maps them to the tools.
- **Views.**
  - `details-view.js`' card gains the two buttons.
  - `diff-view.js`' header gains the ⋯ button.
  - The footer notice gains an optional button, for Undo and Show in Finder.
  - `main.js` wires them, through `actionBlocker` and `reload()` as Switch does.

## Dependencies

None added. Swift tools 6.0 (Swift 6 language mode), macOS 14, and git ≥ 2.36 at runtime, unchanged.

- **git:**
  - `restore` (2.23) is no-overlay by default: tracked paths that aren't in the source are removed. With `--staged --worktree` the index matches the source too. It doesn't run hooks.
  - `stash push --include-untracked -- <path>` (2.13) stashes and removes only that path's changes, untracked included. It prints "No local changes to save" and exits 0 when there are none.
  - `archive` runs the smudge filters as a checkout does.
  - `cat-file --filters` (2.11) applies them to one blob.
  - These were checked on git 2.43 in a scratchpad. Under `--literal-pathspecs`, a pathspec of one path works with `stash push` and `restore`, and `:/` matches nothing, so the whole tree is `.` from the top level. `restore` overwrites an ignored file at a tracked path without a word, which is why that case is refused.
- **AppKit:** `NSSavePanel.beginSheetModal(for:)` (macOS 10.6), and `NSWorkspace.activateFileViewerSelecting(_:)` for Show in Finder.

## Open questions and defaults

| Question | Default, and why | What would change it |
|---|---|---|
| What Save a copy saves | A file, or the whole version as a zip (chosen) | Users wanting a folder instead of a zip |
| What Get back restores | The whole version, or one file (chosen) | Users wanting several files at once |
| Changes not saved as a version yet | Set aside in a stash that is kept, with Undo; restored files left uncommitted (chosen) | A list of Heres' stashes, once users lose track of them |
| Confirmation | Always for the whole version; for a file only when an agent works in the folder or the file has unsaved changes (chosen) | Users getting files back by mistake |
| Where file actions show | A ⋯ button in each diff header and the file menus (chosen) | Users missing them in the ⋯ menu |
| The index after Get back | It matches the version, so Undo can tell exactly what changed since | Engineering users wanting unstaged results |
| Ignored files where the version writes | Refused, listing them: git would overwrite them and Undo would delete them | A way to set ignored files aside too |
| Partial clones and Git LFS | The actions fetch missing objects and run Git LFS's filter, as Download fetches: the files must be real | Users on metered connections asking to be asked first |
| Undo's lifetime | The latest Get back, while its notice shows and the window is open | Users wanting Undo after closing |
| Tools in Engineering mode | Off by default, as the roadmap says of the actions that write | Engineering users turning them on often |
| An unborn HEAD | Refused: Undo needs a HEAD to return to | — |

## Risk and rollback

- **Blast radius:**
  - GitCore's action builders and `GitRunner`;
  - the bridge: four requests, two sheets and a Save panel;
  - the catalog and `modes.json`'s defaults;
  - the timeline card, the diff header, the commit and file menus, and the footer notice.
- **Read-only guarantee:** the requests stay read-only. The new commands are action builders marked as writing, run only from a button or a menu item. The tests of the read-only boundary list them.
- **New writes:**
  - **In the folder,** only after the user asks, and after a sheet where the scope says so: the working files and the index; a stash entry, `refs/stash` and its reflog; objects a partial clone or Git LFS fetches.
  - **Outside the folder:** the zip or file the user picked in the Save panel. The panel asks before replacing an existing file.
- **What could break:**
  - **Losing work.**
    - Untracked files go into the stash. Ignored files where the version writes are refused.
    - Undo refuses when anything changed since, so it never overwrites the agent's newer edits.
    - Heres never drops a stash except when Undo applies it.
  - **An agent working in the folder** sees its files change. The sheet says so, and Get this file back always asks in that case.
  - **A stash made while another worktree stashes** is found by its message, as Bring Changes finds its own. When the newest entry isn't Heres', the action stops before restoring anything, and the notice names the message.
  - **Large versions.** `archive` and `restore` run under the action timeout (300 s). A file is streamed to disk, so the 20 MiB output limit doesn't apply.
  - **Engineering parity.** Both tools are off, so Engineering mode shows nothing new unless a tool is turned on.
- **Stored data.** `modes.json` gains `getBack` and `saveCopy`, which older versions keep and ignore. No preferences are added.
- **Rollback:**
  - Revert the steps' commits on `modes`, or don't merge `modes`.
  - Stashes the actions made stay in `git stash list`, named "Heres: before getting back …".
  - A stored choice of the tools is ignored by a version without them.

## Step index

Expected size: about 2,500 lines including tests.

| # | Step | Depends on | Verified by |
|---|---|---|---|
| 1 | The actions in GitCore: `getBack`, `undoGetBack`, `saveArchive`, `saveFile`, their action builders, streaming to a file; `CLAUDE.md`'s rule and GitCore line; `tdd.md`'s list | — | `swift test` (argument building and the read-only boundary; each action, refusal and Undo case on temporary repos, LFS-like filters and untracked, ignored and renamed files included) |
| 2 | The tools and the bridge: `getBack` and `saveCopy` in the catalog; the four requests and their replies; the sheet, the Save panel, Undo's entry and the saved files; Settings' rows; `docs/settings.md`, `CLAUDE.md`'s Heres line | 1 | `swift test` (catalog, decoding and refusals, replies, `AppWords`); `swift run make-fixtures`; `node --test`; mock-mode review of `settings.html?mock`; `scripts/build.sh debug` |
| 3 | Versions on the page: `version-actions.js`' version rules and notices, the card's buttons, the commit menu's items, the gate, the notice's button with Undo and Show in Finder, the mock bridge's answers; the words in both vocabularies | 2 | `node --test` (the module, `menus`, `tools`, `sync`, `words`, `bridge`); mock-mode review of `?mock=website&mode=product` and `?mock=scripted&on=getBack,saveCopy`; one app launch |
| 4 | Files on the page: the file rules in `version-actions.js`, the ⋯ button in diff headers, the file menu's items; `docs/development.md`, README | 3 | `node --test` (the module, `menus`); mock-mode review of `?mock=book&mode=product` (its renamed chapter and deleted image); one app launch |

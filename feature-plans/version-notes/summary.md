# Version notes — plan summary

## Goal

Someone who doesn't program can judge software Heres can't run: an app's screens, the emails a server sends, a bot's messages, what a server returns. After a task, the agent keeps notes with the task's commit: screenshots, examples and check results, each with a sentence or two in plain words. Heres stores them on the Mac and shows them with the version, on the timeline card or in the commit pane, and in the changed file's section. A Product-mode switch asks agents for them.

This is step 6.2, `version-notes`, of [the roadmap's Modes](../../docs/modes-roadmap.md#order). It builds on:

- [`agent-notes`](../agent-notes/summary.md): note sets, their placement and Markdown subset, `heres notes` and `show_notes`;
- [`agent-commits`](../agent-commits/summary.md): the agent switches, the session instruction from the hook and the MCP server, and the Settings cost lines;
- [`timeline`](../timeline/summary.md): the timeline card, which holds notes on the version;
- [`rendered-changes`](../rendered-changes/summary.md): the one scroll, whose sections hold a file's notes;
- [`shown-text`](../shown-text/summary.md): the `app` mock set.

## Scope

- **Branch.** Planned, run and landed on `modes`, like every Modes plan.
- **A kept set** is notes an agent keeps with one commit. Heres keeps every set it's given. It holds:
  - an optional title, as a note set's;
  - 1 to 100 notes, each with:
    - `text`, required, in the notes' Markdown subset, up to 2,000 UTF-16 code units;
    - optionally a `file`, and `lines` in its diff with a `side`, under the same rules as a walk-through note on a commit;
    - optionally an `image`: a PNG or JPEG, known by its first bytes, up to 10 MiB.
  - A set holds at most 20 images.
- **`heres notes --keep [<file> | -]`** keeps a set with a commit. It reads `heres notes`' input, with these rules:
  - Every note has `commit`, and all of them resolve to the same commit. `uncommitted`, `base` and `mergeBase` are refused.
  - `image` is a path relative to the current directory, or absolute.
  - `--keep` with `--background` is a usage error.
  - A folder with a Heres history and no git repository is refused: "Kept notes need a commit, and this folder has no git repository."
  - It checks every image before writing anything, then writes the set. It doesn't need Heres running, and it never opens or launches Heres.
  - It prints `Kept 3 notes with a1b2c3d.`
  - **Exit codes:**
    - 2 for a mistake in the input: `heres notes`' mistakes, an image that can't be read, isn't PNG or JPEG or is too big, more than 20 images, a refused field, notes on different commits, and `--keep` with `--background`. The message names the place, such as `notes[2].image`.
    - 1 for a revision that names no commit, a folder without git, and a set that can't be written.
  - Without `--keep`, `image` is refused: "only kept notes take an image (--keep)". Walk-through notes and `show_notes` are otherwise unchanged.
- **The store.** Sets live in `version-notes/` in Heres' Application Support folder, beside the state file. Only the CLI writes them, and nothing is written in the repository. The layout is under [Persisted data](#persisted-data).
  - **Per repository.** Sets are keyed by the repository's common dir, so every worktree's window shows them.
  - **Size cap.** Each repository's store is capped at 500 MiB. After writing a set, the writer deletes that repository's oldest sets, images included, until it's under the cap. Age is the set file's modification time, and the new set is never deleted.
    - A failed deletion is a warning on stderr. The set is still kept and the exit code is 0.
  - Sets on a commit that no longer exists stay until the cap takes them.
- **The window.** Kept notes show while the Notes tool (`notes`) is on, in both modes.
  - **Which commit's sets show:** those of the shown commit compared with its first parent, by walk-through notes' rule.
  - **Placement,** as walk-through notes are placed:
    - notes without a file go in the details pane, or in the expanded timeline card in Product mode;
    - notes on a file the changes list go at the top of its diff or section, or under the last of their lines that the diff shows;
    - notes on a file the changes don't list go in the details with the existing "which this commit doesn't change" label.
  - **The details block** comes before the walk-through notes and the comments.
    - Each set has a heading: its title, else "Notes from your agent", then "kept {time}" in the log's date format. Its notes follow in order.
    - Sets show oldest first.
  - **A kept note's card** shows:
    - the location label, as a note's card does;
    - its text, in the Markdown subset;
    - its image, scaled to the card's width.

    Kept notes have no number and no current note. The notes bar, stepping and the selection report's `note` stay the walk-through's.
  - **An image's states:**
    - loading;
    - shown;
    - failed, with "The picture couldn't be loaded: {error}".

    Clicking a shown image opens it at full size, fitted to the window, over the page. Esc or a click closes it.
  - **An unreadable set** shows in the details as one line: "A note set couldn't be read: {error}". Examples are a set of another version, or invalid JSON.
  - **The timeline marker.** A timeline card whose commit has kept notes shows a marker with their count, such as "3 notes", or "Unreadable notes" when its only sets are unreadable. Its tooltip reads "Notes your agent kept with this version", or "with this commit" with Git terms on. The lane graph's rows get no marker.
  - **Live.** When a set is kept while a window of its repository is open, the marker appears and the shown commit's notes reload, without a refresh.
- **The Version notes switch** (`versionNotes`) joins the Agent region after Plain replies. It's off in Engineering mode and on in Product mode, like Task commits.
  - **Settings describes it:** "Asks agents to keep screenshots, examples and check results with each version, when a task changes what software shows or does beyond what Heres shows itself."
  - **Its cost line:** "Costs up to about 175 tokens at the start of each agent session in a repository in this mode, and up to about 500 for the keep_notes tool in MCP clients. Applies to new sessions." The counts come from the instruction's and the tool's caps.
  - **The Notes tool's description** gains "and the notes agents keep with versions".
- **The session instruction** is a decision of this plan, capped at 700 characters (581 now):

  > The user reviews each version in Heres, which shows changed files, documents, images and static web pages but can't run the software. When a task changes what an app's screens, an email, a bot's messages or a server's responses show or do, keep notes with the task's commit once it's made, with Heres' keep_notes tool or `heres notes --keep` as the heres skill's version-notes.md says: a screenshot of each changed screen or email, an example such as a request and its response or a short conversation, and the results of checks you ran, each with a sentence or two in plain words.

  - **Where it loads,** as Task commits' instruction does:
    - from `heres hook` on `SessionStart`, for `startup`, `clear` and `compact`;
    - in the MCP server's instructions, for clients other than Claude Code.

    It comes after Task commits' instruction when both are on: separated by a blank line in the hook's context, and on its own line in the MCP instructions.
  - **An unreadable `modes.json`** leaves both instructions out, with the existing report, which now names Version notes too.
- **The `keep_notes` MCP tool** keeps a set, as `heres notes --keep` does. It takes `repo`, `title` and `notes`, where `image` must be an absolute path.
  - It's listed only while the server's repository, resolved at `initialize`, has Version notes on, for every client, Claude Code included.
  - It belongs to the place tools, so turning those off in Settings removes it too.
  - Its definition is capped at 2,000 characters (`AgentCosts.keepNotesTool`), and the places group's cap is measured without it.
  - **Annotations:** not read-only, not destructive, not idempotent, closed world.
- **The skill.**
  - **A new `version-notes.md`** reference covers:
    - when to keep notes (the session instruction asks);
    - the input with `--keep`, and an example;
    - images, with ways to take them: `xcrun simctl io booted screenshot <file>.png` for the iOS Simulator, `adb exec-out screencap -p > <file>.png` for an Android emulator, and `qlmanage -t -s 1200 -o <folder> <email>.html` for an HTML email, which writes `<email>.html.png`;
    - examples as fenced code blocks;
    - the errors.
  - **`SKILL.md`** gains a table row for it, and its "never post notes unprompted" rule excepts notes kept with a version when the session asks for them.
  - **`mcp.md`** lists `keep_notes`.
- **Mock mode.** `?mock=app` and `?mock=app&mode=product` show kept sets on the `app` set's commits, whose replies `make-fixtures` records into `app.json`:
  - "Friendlier renewal reminder": a phone screenshot of the reminder, an example reminder email as a code block on the server's reminder file, and a checks note;
  - "Add German translations": a screenshot of the German screen;
  - one set of another version, which shows as unreadable.

  `?versionNoteImageError` fails every image. Sets without recorded replies get no marks.
- **Docs:**
  - `docs/cli.md`: `--keep`.
  - `docs/settings.md`: the switch, the Notes tool, the store and its cap.
  - `docs/mcp.md`: `keep_notes`.
  - `docs/claude-code.md`: the instruction.
  - `docs/development.md`: the mock set's kept notes.
  - README: version notes in Product mode.
  - `docs/modes-roadmap.md`: Software that isn't a website. HTML emails become screenshots the agent renders, and kept notes are stored as above.
  - `CLAUDE.md`'s commands, Architecture and the hook rule. Approving this plan approves the `CLAUDE.md` edits its steps list.

## Out of scope

- Notes on Heres' own versions or on the unsaved changes, for agents that don't commit. This can be added later: pending notes that the version keeper attaches to the version it records.
- HTML attachments that Heres renders itself. Agents render emails to PNG.
- Images in walk-through notes and `show_notes`.
- Comments on a kept note or its image. Marking a rectangle on a screenshot is 6.3 `dropped-screenshots`.
- Deleting or editing kept sets from the window or the CLI, and managing the store in Settings: the sets of repositories that are gone, and the cap.
- A marker on the lane graph's rows.
- Kept notes on a range's summary or on the uncommitted changes.
- Carrying kept notes off the Mac: 9 `mailbox-relay`.
- Downscaling or re-encoding images.

## Approach

- **GitCore** gains `VersionNotes.swift`:
  - the set and its coded form, version 1;
  - the image check;
  - the store: writing, pruning, the marks, a commit's sets and an image.

  The CLI writes through it and the app reads through it. Foundation only.
- **CLI:**
  - `NotesInput` gains `image`, and the decoder takes whether the set is kept and where relative paths start.
  - One function resolves, checks and writes a kept set. `heres notes --keep` and `keep_notes` both call it.
- **App:**
  - The bridge answers three requests for its window's repository.
  - An FSEvents stream on `version-notes/` sends `versionNotes` events to the pages of the repository whose store changed.
- **Page:**
  - The pure `version-notes.js` parses the replies, turns sets into notes that `notes.js`' `notesOn`, `notesByPane` and `placeNotes` place, and words the marker.
  - The details, diff, one-scroll and timeline views draw kept cards, images and the marker. A shared viewer shows an image at full size.
- **Agent side:**
  - `versionNotes` joins the catalog.
  - The instruction joins `AgentInstructions.swift`. The hook takes the instructions joined, and the MCP server takes them as a list.
  - `keep_notes` is filtered at `initialize` by the repository's tools, as Task commits' instruction is.

### Persisted data

```
version-notes/<repo id>/<commit hash>/<set id>.json
version-notes/<repo id>/<commit hash>/<set id>-<n>.png | .jpg
```

- `<repo id>` is `KeptVersions.folderID` of the common dir's `RepoKey`.
- `<set id>` is a UUID.
- `<n>` is the note's 1-based index in the set.

A set file, version 1:

```json
{"version": 1, "repository": "/Users/sam/PetCover/.git", "commit": "<full hash>", "time": 1766160000, "title": "Renewal reminder",
 "notes": [{"text": "The reminder now asks before renewing.", "image": "<set id>-1.png"},
           {"file": "server/reminders.py", "lines": {"side": "new", "start": 40, "end": 52}, "text": "…"}]}
```

- Each image is written before the set file, and the set file is written atomically, so a reader never sees a set without its images.
- A reader meeting another version, or a file that breaks a rule, reports it as an unreadable set naming the file and the reason. It never deletes it; only pruning deletes.

### Bridge contract

| Request | Params | Reply |
|---|---|---|
| `versionNoteMarks` | none | `{marks: [{commit, notes, images, unreadable}]}`: the window's repository's commits with set files, counting their readable notes and images and their unreadable sets |
| `versionNotes` | `{commit}`, a full hash | `{sets: [{id, time, title?, notes: [{file?, lines?: {side, start, end}, text, image?: {name, type, size}}]} \| {id, error}]}`, oldest first |
| `versionNoteImage` | `{commit, set, name}`: a full hash, a UUID, and `<set>-<n>.png\|jpg` | `{type: 'image/png' \| 'image/jpeg', content}`, base64; a missing file fails with `imageGone` |

- The event `{type: 'versionNotes'}` goes to every page of a window whose repository's store folder changed.
- A window of a folder with a Heres history gets empty marks, since the CLI keeps no sets there.

## Dependencies

None added. The toolchain is unchanged:

- Swift 6.4.4, with tools 6.0 and Swift 6 language mode;
- Node 24;
- macOS 14 at runtime;
- git as today, with no new git command. The CLI resolves revisions with the existing `rev-parse` reads.

Agents take screenshots with tools Heres never runs: `xcrun simctl` (Xcode), `adb` (Android platform tools) and `qlmanage` (macOS). `qlmanage -t -s 1200` was checked here: it renders an HTML email to a 1200×1200 PNG.

## Open questions and defaults

| Question | Default, and why | What would change it |
|---|---|---|
| Versions without commits | Commits only (chosen). Product's Task commits makes agents commit after each task | Agents that don't commit asking for notes: pending notes attached by the version keeper |
| HTML emails | The agent renders a PNG with `qlmanage` (chosen) | Emails that need to be read at full width: HTML attachments in a sandboxed web view |
| Images per set, and their size | 20, up to 10 MiB each: a phone screenshot is 1–4 MB, and 10 MiB matches the `content` request's cap, whose base64 the bridge already carries | Agents hitting them |
| Store cap | 500 MiB per repository, oldest sets first. About 80 tasks with three 2 MB screenshots each | Users losing notes they wanted: a Settings control |
| The command's shape | `heres notes --keep`, sharing the input format, so agents learn one format | — |
| `keep_notes` listing | Only while the repository's mode has Version notes on, so Engineering pays no context for it | Users wanting it without the instruction: list it in the places group |
| Whether agents keep notes when asked | Step 5's launch checks it once: a task changing a mobile screen's text in a Product scratch repository ends with a kept set holding a screenshot | Agents skipping them: strengthen the wording within the cap |

## Risk and rollback

- **Read-only guarantee:** unchanged. No git command is added. The CLI only resolves revisions, and the app only reads the store.
- **New writes,** all in Heres' Application Support folder:
  - the CLI writes sets and their images, and deletes sets past the cap;
  - the app creates the `version-notes/` folder at launch, to watch it.

  Nothing is written in a repository or a folder.
- **Stored data:**
  - `version-notes/` is new, and older versions of Heres ignore it.
  - `modes.json`'s format is unchanged. A stored `versionNotes` value is read by this version, and kept and ignored by older ones.
- **Paths from the page:** `versionNoteImage` takes a full hash, a UUID and a name matching `<UUID>-<n>.png|jpg`, so it reaches no file outside the window's repository's store.
- **Images agents pass:** only files whose first bytes are PNG or JPEG are copied, so no other file reaches the store. Nothing leaves the Mac.
- **What could break:**
  - **Engineering parity.** A mistake could add the instruction or the tool in Engineering mode. Tests assert, for a repository in Engineering mode, the hook's output, the MCP instructions and `tools/list` as today.
  - **The details pane and the one scroll.** Kept cards beside walk-through notes and comments could break their placement, line selection or the split layout's alignment. The mock-mode review in step 3 checks each.
  - **Large images.** A 10 MiB image is about 13.4 MB of base64 over the bridge. Images load only when their card is drawn, and are cached for the window's life.
  - **Disk use.** It's bounded by the cap per repository. Repositories that are gone keep their sets until Settings manages the store, which is out of scope.
  - **Agents keeping notes unprompted.** That's the feature, with Version notes on. Kept notes never change what the window shows, and turning the switch off stops them in new sessions.
- **Rollback:** revert the steps' commits on `modes`, or don't merge `modes`. `version-notes/` stays unused; delete it by hand.

## Step index

Expected size: about 2,000 lines including tests.

| # | Step | Depends on | Verified by |
|---|---|---|---|
| 1 | The store and `heres notes --keep`: kept sets, images and the store in GitCore, with writing, pruning and reading; `image` and the kept rules in the input; `--keep`'s parsing, help and output; `docs/cli.md`, `CLAUDE.md` | — | `swift test` (the coded form and its rules, the image check, writing and pruning on a temporary store, reading marks, sets and images, unreadable sets; the input's kept rules and image errors; a kept set end to end on a temporary repository and store, and a folder with a history refused) |
| 2 | Reading kept notes: the three bridge requests in GitCore and the app's bridge; the app's store watcher and the `versionNotes` event; `make-fixtures` recording the app set's kept notes, with drawn screenshots, into `app.json`; the mock bridge; `version-notes.js` | 1 | `swift test` (the requests' decoding and rejections, the replies on a temporary store, the watcher calling back with the changed repositories); `swift run make-fixtures`; `node --test` (parsing, malformed replies, sets as placed notes, the marker's words) |
| 3 | Kept notes in the window: kept cards in the details pane, the timeline card, the diff and the one scroll; images, their states and the viewer; the timeline marker; reloading on the event; the Notes tool's description; `docs/settings.md`, `docs/development.md` | 2 | `node --test`; mock-mode review of `?mock=app&mode=product` and `?mock=app`, with `?versionNoteImageError`; launch, asked first: a set kept on a scratch repository appears live |
| 4 | The Version notes switch and `keep_notes`: the catalog, the instruction's and the tool's caps in `AgentCosts`, the `modes` reply's costs, the Settings row and cost line, the tool and its listing by mode, the recorded modes and settings fixtures; `mcp.md`, `docs/mcp.md`, `docs/settings.md` | 1 | `swift test` (the catalog's order and defaults, the reply's costs, the tool's cap, decoding and result, its listing per mode and client, an unreadable modes file); `swift run make-fixtures`; `node --test` (the cost line); mock-mode review of `settings.html?mock` |
| 5 | The session instruction: the text, the hook and the MCP instructions; the skill's `version-notes.md` and `SKILL.md`; `docs/claude-code.md`, `docs/mcp.md`, README, `docs/modes-roadmap.md`, `CLAUDE.md` | 4 | `swift test` (the text's cap, the hook by source and mode with both instructions, the server by client and mode, the skill's caps); `scripts/build.sh debug`; launch, asked first: a Product-mode task that ends with a kept set with a screenshot, and the same task in Engineering mode keeping none |

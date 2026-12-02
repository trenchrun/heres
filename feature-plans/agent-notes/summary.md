# Agent notes — plan summary

## Goal

An agent speaks inside Heres. It posts notes pinned to commits, files and diff lines, and the user steps through them in order. A guided tour, for requests such as "walk me through this branch" or "how did X evolve", is a note set read from first to last. A review's notes are the same kind of set, stepped through or browsed.

## Scope

- **A note set** has an optional title and 1 to 100 notes, in order. Each note has text in a Markdown subset, at most 2,000 characters (UTF-16 code units), and is on:
  - a commit, compared with its first parent, or with the empty tree for a root commit;
  - the uncommitted changes, compared with HEAD;
  - or a range: from a base to a commit, or from a base to the working tree;
  - and optionally a file in it, and lines in the file's diff, numbered as `--side` numbers them.
- **`heres notes [--background] [<file> | -]`** reads a note set as JSON from the file, or from stdin when no file or `-` is given. It checks the set in the current directory's repo and shows it in Heres.
  - Input:
    ```json
    {
      "title": "How renames are parsed",
      "notes": [
        {"commit": "HEAD~2", "text": "This commit adds rename detection."},
        {"commit": "HEAD~2", "file": "web/js/parse.js", "lines": "40-58", "text": "Pairs each `R` entry with its old path."},
        {"uncommitted": true, "file": "web/js/main.js", "lines": "12", "side": "old", "text": "Replaced below."},
        {"base": "main", "commit": "HEAD", "mergeBase": true, "file": "README.md", "text": "The branch's doc change."}
      ]
    }
    ```
  - Fields of a note:
    - `commit`: any revision, as `--commit` takes it; or `uncommitted`: `true`. One of the two is required, and not both.
    - `base`: a revision that makes the note's place a range, as `heres diff <base> <commit>` or `heres diff <base>` compares.
    - `mergeBase`: `true` uses the merge base of `base` and `commit`, or of `base` and HEAD with `uncommitted`, as `heres diff --merge-base` does. It requires `base`.
    - `file`: a path relative to the repo's top level, as git prints it and `heres selection` reports it.
    - `lines`: `<n>[-<m>]`, as `--lines` takes it. It requires `file`.
    - `side`: `old` or `new` (the default), as `--side` takes it. It requires `lines`.
    - `text`: required, not blank.
  - `title` is optional: one line of at most 200 characters. Unknown keys are rejected at both levels.
  - Each distinct revision resolves once, and each distinct merge base once. Ends with several merge bases use the first, with `heres diff`'s warning on stderr.
  - Errors:
    - A mistake in the input exits 2, without the usage text. That covers a file that can't be read, input over 1 MiB, JSON that doesn't decode or breaks a rule, and no file given while stdin is a terminal. A rule broken names its place and the problem, such as `notes[2].lines: expected <n>[-<m>] …`.
    - A revision that names no commit, and ends without a merge base, exit 1 with `heres diff`'s messages.
  - A folder named `notes` opens as `heres ./notes`.
- **Handoff:**
  - The CLI writes the checked set, with full hashes, to `notes/<UUID>.json` in Heres' Application Support folder, beside `selection.json`. It then opens `heres://open?repo=<root>&notes=<UUID>[&background=1]`, and deletes the file itself when the open fails.
  - The app reads the file, checks it again, deletes it and shows the set in the repo's window. A missing or invalid file shows an alert, as a bad link does.
  - `notes` excludes `commit`, `uncommitted`, `base`, `file` and `lines` in the URL.
  - The app removes the `notes/` folder at quit.
- **The window:**
  - **One set per window.** A new set replaces it. A set lasts until the user closes it or the window closes; nothing is saved.
  - **Arrival** shows the first note. `--background` updates the window without bringing Heres to the front, as for `heres`.
  - **The notes bar,** below the toolbar, has:
    - the title, or "Notes from your agent";
    - the position, such as "3 of 7", which shows the current note again when clicked;
    - previous and next, disabled at the ends;
    - and a close button.

    Its buttons take no focus, so the log keeps it. View ▸ Previous Note (⌘[) and Next Note (⌘]) step too. Without a set, they show the notice "There are no notes from your agent."
  - **Stepping** to a note shows it as a `heres` or `heres diff` target would. It selects the note's commit, turns on the Uncommitted mode, or opens its range, replacing an open one. Then it selects the note's file and lines, with the same notices. Two differences:
    - A note on a commit that the open range's log lists keeps the range open and selects the commit in its log. Other notes on a commit close an open range first, as a target does.
    - A note in the diff already shown selects its lines and scrolls to its card, without reloading the diff.
  - **Cards.** Every note on what the window shows appears as a card. It shows the note's number, where it is (such as "Lines 40–58", "Old line 12" or "File"), and its text. The current note's card is highlighted, and clicking a card makes that note the current one.
    - **Under lines:** a note with lines shows under the last of its lines that the diff shows, in the note's order when several end on the same line.
      - In the split layout, the card goes in its side's column. The other column leaves the same space, so rows stay aligned.
      - Cards wrap at their column's visible width, don't scroll sideways with long lines, and aren't selected or copied with the lines.
    - **At the top of the diff:**
      - notes on the file without lines;
      - notes whose lines the diff doesn't show, labelled as not in the diff;
      - and every note on the file while the diff shows no rows: binary, LFS, mode only, empty, no content changes, or a large diff not yet shown.
    - **In the details pane,** under the commit's details or the summary of the uncommitted changes or the range:
      - notes without a file;
      - and notes on a file the shown changes don't list, labelled so.
    - Notes on the uncommitted changes or a working-tree range are placed again at their line numbers on each refresh.
  - **Markdown subset:**
    - Paragraphs keep their line breaks. Lists are bulleted (`-`, `*`, `+`) or numbered (`1.`, `1)`), one level deep.
    - Fenced code blocks, inline code, bold and italic are formatted.
    - Everything else shows as typed: headings, links, images, quotes, tables and HTML.
    - The page builds the DOM from text nodes only.
- **Selection and Send:**
  - The report gains `note`: the current note's `number`, `count` and `text`. It is set while the window shows what the note is on (its commit, uncommitted changes or range, and its file when it has one), and null otherwise.
  - A Send carries it.
  - Files without `note` read it as null, and the state file stays version 1.
- **Skill and docs:**
  - The skill gains a section on notes:
    - post them only when the user asks for a walk-through, a tour or notes in Heres;
    - the input format and an example;
    - keep notes short and post a new set after editing lines that notes are on;
    - the CLI's exit codes for a wrong revision.
  - Reading the selection gains `note`.
  - README and `CLAUDE.md` commands are updated. Approving this plan approves the `CLAUDE.md` edits its steps list.

## Out of scope

- Notes that outlast the window, several sets in one window, and dismissing single notes.
- Notes the user writes, and the agent replying to or resolving them: `review-comments`, which builds on these cards and may give notes ids.
- Following lines that moved, or marking notes outdated.
- Marks for notes in the files pane or the log.
- Links in notes, clickable or not. Also headings, quotes, tables and nested lists.
- Clearing or changing notes from the CLI, other than posting a new set.
- Links to note sets (`heres link`).
- Notes on a merge compared with a parent other than its first.
- Path-limited ranges, as for `range-review`.

## Approach

1. **GitCore.**
   - `NoteAnchor` holds what a note is on: a commit or the uncommitted changes, a base, a file and lines. It applies the rules `OpenTarget` applies to those fields, through one shared validation, and also requires a commit or uncommitted.
   - `Note` adds the text, and `NoteSet` the title and the limits.
   - `NoteSet`'s coded form is version 1. It holds full hashes, and each note in `takeNavigation`'s target shape plus `text`. The CLI writes this form, the app reads it, and the page receives it.
   - GitCore writes a set under a new UUID, takes one (read, check, delete), and removes the folder.
   - `OpenTarget` gains `notes`, `SelectionReport` gains `note`, and `BridgeReply` gains the notes reply.
2. **CLI.**
   - The input decodes in the CLI target, with revisions as typed.
   - Each note's revisions map onto `heres diff`'s `DiffRevisions` and resolve through `CLI.resolveEnds`, behind a cache keyed by the typed revisions.
   - The resolved notes build a `NoteSet`, which is written and opened.
3. **App.**
   - The bridge's pending navigation holds either a target or a note set. The latest wins, and `takeNavigation` returns it.
   - The View menu's two commands send `nextNote` and `previousNote` command events.
4. **Page.**
   - The pure `notes.js` decides:
     - which notes are on what the window shows;
     - where each goes: the details pane, the top of the diff, or under a row on a side;
     - the report's `note`;
     - and whether a note keeps the open range.
   - The pure `markdown.js` parses note text.
   - `notes-view.js` draws the bar and the cards, which the diff and details views place.
   - In `main.js`, a note applies through the same path a `takeNavigation` target takes.
5. **Fixtures.**
   - `make-fixtures` writes `web/test/fixtures/scripted-notes.json`, a `NoteSet` on `ScriptedRepo`'s commits, which it finds by subject. The set covers each placement, on the commits, uncommitted changes and ranges the fixtures already record.
   - The mock bridge's `?notes` returns that set from `takeNavigation`.

**Bridge contract:**
- `takeNavigation` → today's shapes, or `{notes: {version: 1, title?, notes: [{commit?, uncommitted?, base?, file?, lines?: {side, start, end}, text}]}}`. Absent fields are left out, as in a target.
- `setSelection` and `sendSelection` gain `note: {number, count, text} | null`.
- Command events `nextNote` and `previousNote`.

## Dependencies

None new. Swift 6.1.2, Node 24, macOS 14, git ≥ 2.31 at runtime (unchanged; checked against the installed Apple git 2.39.5). No new git commands: the CLI resolves revisions and merge bases with the existing `resolveCommit` and `mergeBases`.

## Open questions and defaults

| Question | Default, and why | What would change it |
|---|---|---|
| Notes and tours | One set, always steppable (chosen) | — |
| How long a set lasts | Until closed, replaced or its window closes (chosen) | — |
| Notes on uncommitted lines that move | They stay at their line numbers, listed at the top when not in the diff (chosen) | Agents' notes going stale often: mark them outdated by text |
| Note text | The Markdown subset (chosen) | — |
| Sets per window | One. A new set replaces it, as an open replaces what the window shows | Users wanting several agents' notes side by side |
| Arrival | Shows the first note: agents post notes only when the user asks | Agents posting notes nobody asked for: a quiet option |
| A commit note while a range is open | Keeps the range when its log lists the commit. A branch tour mixes the combined changes with the branch's commits | — |
| Paths in the input | Relative to the repo's top level, as git prints them and `heres selection` reports them. `--file` stays relative to the current directory | — |
| Revisions in the input | Any revision, resolved by the CLI as `--commit` resolves; `mergeBase` matches `heres diff`'s `...` and `--merge-base` ranges | — |
| Limits | 100 notes, 2,000 characters each, a 200-character title, 1 MiB of input. They keep a diff readable, and the report's note well inside the hook's 9,000-character context | Agents hitting them |
| The report's `note` | The current note, only while the window shows what it is on, so that a Send of an unrelated selection carries no stale note | — |
| Stepping past the ends | Stops; the buttons disable | — |
| Shortcuts | ⌘[ and ⌘], unused in Heres | A conflict found at launch |
| Exit codes | 2 for mistakes in the input, which need no repo; 1 for a revision naming no commit, as `--commit` does | — |

## Risk and rollback

- **Read-only guarantee:** unchanged. `heres notes` runs the existing `rev-parse` and `merge-base` reads.
- **New writes,** all in Heres' Application Support folder:
  - `heres notes` writes `notes/<UUID>.json`, which the app deletes once read.
  - The app removes the folder at quit, so a file left by a crash goes at the next quit.
  - The folder isn't removed at launch. When `heres notes` launches Heres, the URL arrives after `applicationWillFinishLaunching`, so a removal there would delete the file about to be read.
- **Links from any source:** a web page can open `heres://open?…&notes=<UUID>`. The parameter must parse as a UUID, so it names a file in `notes/` and no other path. Such a file exists only between a CLI's write and the app's read.
- **Version skew:**
  - An older app opening `notes=` shows its "not a parameter this version of Heres supports" alert.
  - An older `heres` treats `heres notes` as a folder named `notes`.
  - The selection file stays version 1, and older readers ignore `note`.
  - A notes file of another version, written by a newer CLI while an older app runs, gets an alert naming the version.
- **Context budget:** `json(within:)` drops lines, never note text. The hook's 9,000 characters can be passed only when four or more windows of the session's repository, in its worktrees, each hold an untaken Send with a long note. Claude Code then shows its preview.
- **The diff with cards:** cards between rows could break line selection, the lines `heres selection` reports, line targets, or the split layout's alignment. The mock-mode review in step 3 checks each.
- **Shortcuts:** step 4 checks ⌘[ and ⌘] at launch, with focus in the log, the diff and the search field. If the page swallows them, the page handles them as it handles ⌘↩.
- **Skill ahead of the command:** the skill links into the checkout. Run `scripts/install.sh` after merging.
- **Stored state:** none.
- **Rollback:** revert the steps' commits. Nothing to migrate. A reverted app leaves any unread notes files in Application Support, where they do nothing.

## Step index

Expected size: about 2,200 lines including tests.

| # | Step | Depends on | Verified by |
|---|---|---|---|
| 1 | GitCore contracts: `NoteAnchor`, `Note` and `NoteSet` with their coded form, limits and checks, write, take, discard and folder removal; `Params` rejecting unknown keys; `OpenTarget.notes`; `SelectionReport.note`; the notes reply | — | `swift test`: validation and rejections, coding round trips, the file written, taken once, discarded and removed, URL reading and writing, report coding and older files, the reply's shape |
| 2 | The page's data: `scripted-notes.json` from `make-fixtures`, `markdown.js`, `notes.js`, the mock bridge's `?notes` | 1 | `swift run make-fixtures` (`scripted.json` unchanged); `node --test` |
| 3 | Notes in the page: the bar, cards in the diff and details panes, Markdown drawn, stepping, the report's `note`, the `nextNote` and `previousNote` commands | 2 | `node --test`; mock-mode review in Safari of each state on `?mock&notes` |
| 4 | `heres notes` and the app: input decoding, resolution and errors, writing and opening, help; taking the file, the pending navigation, removal at quit, View ▸ Previous and Next Note; the skill, README and `CLAUDE.md` | 1, 3 | `swift test` (parsing, input errors, resolution with stubs, the revision cache); `swift run heres-cli notes` on bad input; launches, asked first, of a set on a scratch repo with each kind of note, in the foreground and background; the shortcuts; skill review |

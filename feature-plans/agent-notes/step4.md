# Step 4 — `heres notes` and the app

## Goal

An agent posts a note set with `heres notes`, and Heres shows it. The CLI checks the input, resolves its revisions and hands the set over through Application Support. The app takes the set, delivers it to the page, and steps through it from the View menu. The skill teaches agents when and how to post notes.

## Files affected

- `Sources/heres-cli/NotesInput.swift` (new): the input as typed, decoding it with its errors, and resolving it into a `NoteSet`.
- `Sources/heres-cli/CLI.swift`: the `notes` command, reading its input, writing and opening the set, usage and help.
- `Tests/CLITests/NotesInputTests.swift` (new), `Tests/CLITests/CLITests.swift`: the tests below.
- `Sources/Heres/AppDelegate.swift`: taking the set a target names, and removing the notes folder at quit.
- `Sources/Heres/Bridge.swift`: the pending navigation holds a target or a set; the `nextNote` and `previousNote` events.
- `Sources/Heres/RepoWindowController.swift`: `showNotes(_:)`, and the `previousNote(_:)` and `nextNote(_:)` actions.
- `Sources/Heres/MainMenu.swift`: View ▸ Previous Note (⌘[) and Next Note (⌘]).
- `skills/heres/SKILL.md`, `README.md`, `CLAUDE.md`: the docs below.

## Change surface

### Input (`NotesInput.swift`)

```swift
/// A note set as `heres notes` reads it: revisions as typed, every other field checked.
struct NotesInput: Equatable {
    let title: String?
    let notes: [NoteInput]
}

/// One note as typed: what it is on, its file and lines, and its text.
struct NoteInput: Equatable {
    let place: NotePlace
    let file: RepoPath?
    let lines: LineRange?
    let text: String
}

/// What a note is on, as typed: a commit, the uncommitted changes, or a range in `heres diff`'s terms.
enum NotePlace: Equatable {
    case commit(String)
    case uncommitted
    case range(DiffRevisions)   // .commits or .workingTree
}

/// A mistake in `heres notes`' input, reported on stderr with exit code 2 and without the usage.
struct NotesInputError: Error, Equatable {
    let message: String
}
```

```swift
extension CLI {
    /// The most bytes `heres notes` reads.
    static let notesInputLimit = 1 << 20

    /// Decodes `heres notes`' input; throws naming the place of the first mistake, such as `notes[2].lines`.
    static func decodeNotes(_ data: Data) throws(NotesInputError) -> NotesInput

    /// Resolves the input's revisions, each distinct revision and range once, and builds the set to hand over.
    static func resolveNotes(
        _ input: NotesInput, repoName: String,
        resolve: (String) async throws(CLIError) -> CommitHash?,
        mergeBases: (CommitHash, CommitHash) async throws(CLIError) -> [CommitHash],
        warn: (String) -> Void
    ) async throws(CLIError) -> NoteSet
}
```

```swift
let set = try await resolveNotes(try decodeNotes(data), repoName: repo.client.repo.name, resolve: …, mergeBases: …, warn: { printError("heres: \($0)") })
```

**`decodeNotes`.** The input is a JSON object with `title` (optional) and `notes`. Each note's keys are `commit`, `uncommitted`, `base`, `mergeBase`, `file`, `lines`, `side` and `text`, as `summary.md`'s Scope lists them. Messages are `<place>: <problem>`, where the place is `notes`, `title`, `notes[<index>]` or `notes[<index>].<key>`, with indices from 0. It rejects:
- **The input as a whole:**
  - input that isn't JSON, or isn't an object;
  - an unknown key, at either level;
  - `notes` that is missing, isn't an array, or doesn't hold 1 to `NoteSet.maxNotes` objects.
- **Values:**
  - `title` that `NoteSet.checkTitle` rejects;
  - `text` that is missing or that `Note.checkText` rejects;
  - `commit` or `base` that isn't a string `Revision` accepts;
  - `uncommitted` or `mergeBase` that isn't `true`;
  - `file` that isn't a string `RepoPath` accepts, with `RepoPath`'s reason;
  - `lines` that isn't a string `LineRange` reads, with `--lines`' message;
  - `side` other than `old` or `new`.
- **Combinations:**
  - both `commit` and `uncommitted`, or neither;
  - `mergeBase` without `base`;
  - `lines` without `file`;
  - `side` without `lines`.

These are the CLI's own rules for each field, so a set that decodes always builds once its revisions resolve.

The place maps as follows:
- `commit` without `base` → `.commit`.
- `uncommitted` without `base` → `.uncommitted`.
- `base` with `commit` → `.range(.commits(base:head:mergeBase:))`.
- `base` with `uncommitted` → `.range(.workingTree(base:mergeBase:))`.

**`resolveNotes`:**
- `.commit` resolves through `resolve`. A nil result fails with "`<rev>` doesn't name a commit in `<repo>`.", as `--commit` does.
- `.range` resolves through `CLI.resolveEnds`, with its messages and its warning on several merge bases.
- **Caches:**
  - one maps each typed revision to its result, inside `resolve`;
  - one maps each distinct `DiffRevisions` to its ends, around `resolveEnds`;
  - so each distinct revision and range resolves once, and each warning prints once.
- The results build `NoteAnchor`s, `Note`s and the `NoteSet`, in input order. A `GitError` there becomes a `CLIError`, though decoding has already ruled out every rule it checks.

### Command (`CLI.swift`)

```swift
case notes(file: String?, background: Bool)   // in CLICommand; nil and "-" read stdin
```

- **Parsing `notes [--background] [<file> | -]`:**
  - `-h` and `--help` give the help.
  - Usage errors: `--background` given twice, an unknown option (anything else starting with `-`, except `-` itself), and a second file ("only one file may be given").
- **Running,** in order:
  1. **Read the input** from the file, relative to the current directory, or from stdin. Exit 2 when:
     - stdin is a terminal: "heres notes reads a note set as JSON from a file or stdin";
     - the file can't be read: "`<path>` can't be read: `<reason>`";
     - the input passes `notesInputLimit`: "the input is over 1 MiB".
  2. **`decodeNotes`.** A `NotesInputError` prints `heres: <path or stdin>: <message>` and exits 2.
  3. **Open the repo** containing the current directory, then `resolveNotes`. Failures exit 1.
  4. **Write the set** to `NoteSet.folder(besides: SelectionSnapshot.fileURL)`. Then open `OpenTarget(folder: root, commit: nil, file: nil, background:, notes: id)` in the app, as `heres` opens a target. When the open fails, `NoteSet.discard` deletes the file, and the command exits 1 with the open's message.
  5. On success it prints nothing and exits 0.
- **Help:**
  - The usage gains `heres notes [--background] [<file> | -]`.
  - A paragraph says what it does, lists the note fields, and says that paths are relative to the repo's top level, that a new set replaces the window's set, and that a folder named `notes` opens as `./notes`.

### App

- **`AppDelegate`:**
  - For a target with `notes`, it takes the set with `NoteSet.take` before opening the repo. A failure shows `showFailure("Heres can't show these notes.", error)` and stops there.
  - Once the window shows, it calls `controller.showNotes(set)`.
  - `applicationWillTerminate` also calls `NoteSet.removeFolder`, logging a failure with `NSLog`, as `SelectionStore` logs its own.
- **`Bridge`:**
  - The pending navigation is one of a target or a note set. The latest queued replaces any the page hasn't taken.
  - `queueNotes(_ set: NoteSet)` sends `navigate`, as `queueNavigation` does.
  - `takeNavigation` replies `BridgeReply.navigation` or `BridgeReply.notes`.
  - The events `.previousNote` and `.nextNote` send `{type: "command", name: "previousNote" | "nextNote"}`.
- **`RepoWindowController`:** `showNotes(_ set: NoteSet)` queues the set. `@objc previousNote(_:)` and `nextNote(_:)` send the events.
- **`MainMenu`:** in View, after Toggle Uncommitted Changes, a separator, then Previous Note (⌘[) and Next Note (⌘]). Both stay enabled; the page answers without a set (step 3).

### Docs

- **`skills/heres/SKILL.md`:**
  - **Description:** gains posting notes and guided tours in Heres when the user asks for a walk-through, or for notes in Heres.
  - **A section "Showing notes",** after the uncommitted changes and ranges. It covers:
    - **When:** only when the user asks to be walked through changes or history, or to see notes or an explanation in Heres; never unprompted.
    - **How:** `heres notes [--background]` from the repo's folder, with the JSON on stdin through a quoted heredoc, as one example covering a commit note, a line note, an uncommitted note and a branch's range with `mergeBase`.
    - **The fields,** and that paths are relative to the repo's top level.
    - **What happens:** Heres shows the first note and the user steps through the set; a new set replaces the window's set.
    - **Writing notes:**
      - one point per note, a few sentences;
      - for a tour, notes in the order to read them;
      - lines that the diff shows, since others show at the top;
      - a range note matches the range the user opens with `heres diff` only when its ends are the same, so `"base": "main", "commit": "HEAD", "mergeBase": true` matches `heres diff main...HEAD`;
      - after editing lines that notes are on, post the set again.
    - **Limits:** 100 notes, 2,000 characters each, and a 200-character title. The Markdown subset, with no links, since they show as typed.
  - **Reading the selection** gains `note`: the current note's `number`, `count` and `text`, present while the user is on that note's commit, changes or range, and its file; null otherwise.
  - **Errors:**
    - exit 2 from `heres notes` names the place in the input to fix;
    - "doesn't name a commit" means a revision to fix, not a message to relay.
  - **Limits** gains that notes live in the window only: Heres writes nothing to the repo.
- **`README.md`:**
  - Usage gains `heres notes` with a short input example.
  - The window's description gains the notes bar, the cards, and View ▸ Previous Note and Next Note.
- **`CLAUDE.md`,** approved with the plan:
  - Commands gains: "Show an agent's notes in the current directory's repo: `heres notes [--background] [<file> | -]`, reading a note set as JSON from the file or stdin: an optional title and up to 100 notes, each on a commit, the uncommitted changes or a range, with an optional file and lines, and Markdown text. The window shows the first note and steps through them."
  - Architecture's `Sources/heres-cli` entry gains: "`heres notes` checks a note set, writes it to Heres' Application Support folder and hands the app a `heres://open` URL naming it."

## Verification

- `swift test`, with new tests:
  - **`CLITests`:**
    - parsing `notes`, `notes -`, `notes set.json`, `notes --background set.json`, and `--help`;
    - errors for two files, `--background` twice, and an unknown option;
    - `./notes` still parses as an open of the folder `notes`.
  - **`NotesInputTests`:**
    - **`decodeNotes`:**
      - each place mapping: commit, uncommitted, commit range with and without `mergeBase`, working-tree range;
      - `side` defaults to new;
      - one test per rejection listed above, each checking the message's place, such as `notes[1].lines`;
      - text of 2,001 UTF-16 code units, and a title with a line break.
    - **`resolveNotes`,** with stubbed `resolve` and `mergeBases` that count their calls:
      - a set with every place builds the expected `NoteSet`;
      - "HEAD" in five notes resolves once;
      - one range in three notes calls `mergeBases` once and warns once;
      - a revision naming no commit fails with `--commit`'s message;
      - ends without a merge base fail with `heres diff`'s message.
- **Without a launch,** `swift run heres-cli notes` checks:
  - on a file with a broken `lines`, it prints the place and exits 2;
  - with stdin a terminal, it exits 2;
  - on a set naming `nope` as a commit, run in this repo, it exits 1 with "nope doesn't name a commit";
  - `swift run heres-cli --help` shows the new usage and paragraph.
- **Launches, each asked first,** after `scripts/build.sh` and on a scratch repo with a branch and uncommitted changes:
  1. A set with a commit note, line notes on both sides, an uncommitted note, a `main...HEAD` range note with `mergeBase`, and a working-tree range note.
     - Heres shows note 1, and stepping visits each.
     - The `notes/` folder in Application Support is empty afterwards.
  2. `--background`: with the repo's window open, Heres stays behind the terminal; with no window, a window opens behind; with Heres not running, it launches in the background.
  3. ⌘[ and ⌘] step with focus in the log, in the diff, and in the search field. If the page swallows them, the page handles them as it handles ⌘↩.
  4. `heres selection` shows `note` while a note is current and shown. A Send (⌘↩) taken by `heres selection --wait` carries it.
  5. A second set replaces the first.
  6. Quitting Heres removes the `notes/` folder.
- **Skill review:** the section reads correctly against the command's behaviour, and the description loads the skill for "walk me through this branch".

## Left to later steps

Nothing: this step completes the plan. `scripts/install.sh` after merging links the new skill and command.

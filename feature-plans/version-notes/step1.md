# Step 1 — The store and `heres notes --keep`

## Goal

An agent keeps a set of notes, with images, on a commit. `heres notes --keep` checks the set and writes it to Heres' Application Support folder, without the app. GitCore owns the set, the image check and the store, and is the only code that reads or writes it.

## Files affected

| File | Change |
|---|---|
| `Sources/GitCore/VersionNotes.swift` | New: `NoteImage`, `VersionNote`, `VersionNoteSet` and its coded form, and the `VersionNotes` store: write, prune, marks, a commit's sets, an image |
| `Sources/GitCore/GitError.swift` | `imageGone(path:)` |
| `Sources/GitCore/BridgeReply.swift` | `imageGone`'s failure: code `imageGone`, "The picture is gone: {path} was deleted." |
| `Sources/heres-cli/NotesInput.swift` | `NoteInput.image`; `decodeNotes` takes `keep` and applies the kept rules |
| `Sources/heres-cli/KeepNotes.swift` | New: reading a kept set's images, and keeping a set: resolve, check one commit, write and prune |
| `Sources/heres-cli/CLI.swift` | `--keep` in `heres notes`' parsing, help and dispatch |
| `Tests/GitCoreTests/VersionNotesTests.swift` | New |
| `Tests/CLITests/NotesInputTests.swift` | The kept rules and `image` |
| `Tests/CLITests/CLITests.swift` | `--keep`'s parsing and help; keeping a set end to end |
| `docs/cli.md` | `--keep` |
| `CLAUDE.md` | The `heres notes` command line; the GitCore and CLI Architecture lines |

## Change surface

### GitCore

```swift
/// An image a kept note carries, known by its first bytes.
public enum NoteImage {
    public enum Kind: String, Sendable { case png, jpeg }
    /// The most bytes of an image.
    public static let maxBytes = 10 << 20
    /// The kind of `data`: PNG's 8-byte signature, or JPEG's FF D8 FF; nil for anything else.
    public static func kind(of data: Data) -> Kind?
}
```

- `Kind` gives the file extension (`png`, `jpg`) and the MIME type (`image/png`, `image/jpeg`).

```swift
/// A note kept with a commit: its file and lines in the commit's diff, its text, and its image's kind.
public struct VersionNote: Sendable, Equatable {
    public let file: RepoPath?, lines: LineRange?, text: String, image: NoteImage.Kind?
    /// Checks the text as `Note.checkText` does, and that lines come with a file.
    public init(file: RepoPath?, lines: LineRange?, text: String, image: NoteImage.Kind?) throws(GitError)
}
```

```swift
/// The notes an agent keeps with one commit of a repository, written once and never changed.
public struct VersionNoteSet: Sendable, Codable, Equatable {
    public static let version = 1, maxImages = 20
    /// `repository` is the common dir; `time` is in whole seconds.
    public let id: UUID, repository: String, commit: CommitHash, time: Date, title: String?, notes: [VersionNote]
    /// Checks 1 to `NoteSet.maxNotes` notes, at most `maxImages` images, and the title as `NoteSet.checkTitle` does.
    public init(id: UUID, repository: String, commit: CommitHash, time: Date, title: String?, notes: [VersionNote]) throws(GitError)
    /// `<id>-<index + 1>.<png|jpg>`, or nil when the note at `index` has no image.
    public func imageName(at index: Int) -> String?
}
```

- **The coded form** is the summary's set file, version 1.
  - `time` is an integer of seconds since 1970.
  - Each note carries `image` as its file name, so a reader checks that the name is the one `imageName(at:)` gives.
  - Decoding is strict, as `NoteSet`'s is: unknown keys, another version and a broken rule are rejected, with fields named `notes[<index>].<field>`.
- **The store** writes and prunes for the CLI, and reads for the app. Its folders are `version-notes/` beside the state file, then `KeptVersions.folderID(RepoKey(root: commonDir))`, then the commit's full hash:

```swift
/// Notes agents keep with commits, in one folder per repository and per commit.
public enum VersionNotes {
    /// The most bytes a repository's folder holds once pruned.
    public static let repositoryLimit = 500 << 20
    public static func folder(besides stateFile: URL) -> URL
    public static func repositoryFolder(commonDir: String, in folder: URL) -> URL
    /// Writes each image, keyed by note index, then the set file; throws when an image is missing, extra or of another kind.
    public static func keep(_ set: VersionNoteSet, images: [Int: Data], in folder: URL) throws(GitError)
    /// Deletes the repository's oldest sets with their images until it's within `limit`, never `keeping`; returns how many.
    public static func prune(commonDir: String, in folder: URL, keeping: UUID, limit: Int = repositoryLimit) throws(GitError) -> Int
}
```

```swift
extension VersionNotes {
    public static func marks(commonDir: String, in folder: URL) -> [VersionNoteMark]
    public static func sets(commit: CommitHash, commonDir: String, in folder: URL) -> [VersionNoteRead]
    /// Throws `imageGone` when the file is missing, `invalidRequest` when it can't be read or no set of the commit names it.
    public static func image(commit: CommitHash, set: UUID, name: String, commonDir: String, in folder: URL) throws(GitError) -> (kind: NoteImage.Kind, data: Data)
}

/// A commit with set files: its readable notes and images, and its unreadable sets.
public struct VersionNoteMark: Sendable, Equatable { public let commit: CommitHash; public let notes, images, unreadable: Int }
/// A set file as read: the set, or its id (the file name without `.json`) and why it couldn't be read.
public enum VersionNoteRead: Sendable, Equatable { case set(VersionNoteSet), unreadable(id: String, message: String) }
```

Example call site, in the CLI:

```swift
try VersionNotes.keep(set, images: images, in: VersionNotes.folder(besides: stateFile))
```

- **Rules the store keeps.** These are decisions:
  1. Set files are `<UUID>.json` in a commit folder named by the commit's full hash. Readers ignore any other file, except the images a set names.
  2. `keep` creates the folders it needs, writes each image with `.atomic`, then the set file with `.atomic`.
  3. A set whose `commit` differs from its folder's reads as unreadable, with a message naming both.
  4. `sets` lists readable sets by `time`, then by id, and unreadable ones after them, by id.
  5. `prune` adds up the sizes of every file in the repository's folder. While the total is over `limit`, it deletes the set with the oldest set-file modification time, other than `keeping`, together with the images it names. An unreadable set goes alone. Commit folders left empty are removed. It stops when no other set is left.
  6. Nothing but `prune` deletes. A reader never deletes an unreadable file.

### CLI

- **`NoteInput`** gains `image: String?`, the path as typed.
- **`decodeNotes(_:keep:)`.** `keep` defaults to false, which keeps `show_notes`' and `heres notes`' calls as they are. With `keep`:
  - every note needs `commit`, else `notes[<i>]: expected commit; kept notes are on a commit`;
  - `uncommitted`, `base` and `mergeBase` are refused: `notes[<i>].<field>: kept notes are on a commit`;
  - `image` is a non-empty string;
  - more than `VersionNoteSet.maxImages` images is refused: `notes: expected at most 20 images, not <n>`.

  Without `keep`, `image` is refused: `notes[<i>].image: only kept notes take an image (--keep)`.
- **`KeepNotes.swift`:**

```swift
/// Why keeping a set failed: a mistake in the input, exit 2, or anything else, exit 1.
enum KeepFailure: Error { case input(NotesInputError), other(CLIError) }

extension CLI {
    /// Reads each note's image, keyed by note index; relative paths start at `currentDirectory`, or are refused when it's nil.
    static func readImages(_ input: NotesInput, currentDirectory: URL?) throws(NotesInputError) -> [Int: Data]
    /// Resolves the set's commit in `repo`, writes the set beside `stateFile` and prunes; returns the line to print.
    static func keepNotes(
        _ input: NotesInput, images: [Int: Data], repo: Repo, stateFile: URL, now: Date, warn: (String) -> Void
    ) async throws(KeepFailure) -> String
}
```

- **`readImages`'s errors,** each named `notes[<i>].image`:
  - "expected an absolute path", when there's no current directory;
  - "<path> couldn't be read: <reason>";
  - "<path> isn't a PNG or JPEG image";
  - "<path> is over 10 MiB".

  It stops at the size before reading the whole file.
- **`keepNotes`:**
  1. It refuses a history (`repo.client.repo.history == "heres"`) as `.other`: "Kept notes need a commit, and this folder has no git repository."
  2. It resolves each distinct `commit` once, through `repo.resolve`. A revision naming no commit is `.other`, with `heres notes`' message.
  3. Notes resolving to different commits are `.input`: `notes[<i>].commit: names <short>, not <short> as notes[0] does; kept notes are on one commit`.
  4. It builds the set with a new UUID, `repository` = the common dir and `time` = `now` in whole seconds.
  5. It keeps the set, as `.other` when that fails.
  6. It prunes the repository. A prune failure goes to `warn` and doesn't fail the call.
  7. It returns `Kept <n> note(s) with <short hash>.`
- **`heres notes`:**
  - `CLICommand.notes` gains `keep: Bool`. `--keep` may be given once.
  - `--keep` with `--background` is a usage error: "--keep and --background can't be combined".
  - With `--keep`, `postNotes`:
    1. decodes with `keep`, then reads the images from the current directory, both exiting 2 on a mistake;
    2. opens the repository;
    3. keeps the set, printing its line on stdout. `.input` exits 2, and `.other` exits 1.
  - **Help:** the usage line becomes `heres notes [--background | --keep] [<file> | -]`. The paragraph adds: "--keep keeps the notes with their commit instead of showing them: every note is on the same commit, and a note may carry "image", the path of a PNG or JPEG of up to 10 MiB. Heres shows them with that version."
- **`docs/cli.md`:** `--keep`, the kept rules, the store and its cap, and the exit codes.
- **`CLAUDE.md`:**
  - **Commands:** the `heres notes` line gains `--keep`, which keeps the set with its commit in Heres' Application Support folder, with its images, without the app.
  - **Architecture, GitCore:** "keeps the notes agents keep with commits, with their images, in Application Support, pruned to a cap per repository".
  - **Architecture, the CLI:** "`heres notes --keep` checks a kept set and its images and writes it beside the state file".

## Verification

- `swift test --filter VersionNotesTests`:
  - **`NoteImage.kind`:** PNG, JPEG, GIF, text, and empty or truncated data.
  - **The set's checks:** blank text, lines without a file, 0 and 101 notes, 21 images, a bad title.
  - **The coded form:** a round trip; rejection of unknown keys at both levels, version 2, a short hash, a non-integer `time`, and an image name other than `imageName(at:)`.
  - **On a temporary store folder:**
    - `keep` writes the images and then the set, in the commit's folder under the repository's id, and refuses a missing, extra or mismatched image;
    - `marks` counts notes, images and unreadable sets per commit;
    - `sets` orders as the rule says, and reports invalid JSON, version 2 and a mismatched commit as unreadable without deleting them;
    - `image` returns the bytes and kind, throws `imageGone` for a deleted file, and refuses a name no set gives;
    - `prune` deletes by modification time until within a small limit, takes images along, never deletes `keeping` even when it alone passes the limit, removes empty commit folders, and leaves another repository's folder alone.
- `swift test --filter BridgeReplyTests`: `imageGone`'s code and message.
- `swift test --filter NotesInputTests`:
  - each kept rule and its message;
  - `image` refused without `keep`;
  - 21 images;
  - `decodeNotes` without `keep` unchanged on the existing cases.
- `swift test --filter CLITests`:
  - **Parsing:** `notes --keep`, `--keep` twice, `--keep --background`, and the help's lines.
  - **`readImages`:** a relative and an absolute path, a missing file, a text file, a file over 10 MiB, and a relative path with no current directory.
  - **`keepNotes`,** on a temporary repository with a temporary state file:
    - a set on `HEAD` with an image is written under the common dir's id, and the printed line names the short hash;
    - notes on `HEAD` and `HEAD~1` are `.input`;
    - an unknown revision is `.other`;
    - a folder with a Heres history is refused;
    - a linked worktree's set lands in the main repository's folder.
- `swift test`, the whole suite.

The tests use temporary store folders only. Nothing writes the user's Application Support folder.

## Left to later steps

- The app reading the store, and the page showing it: steps 2 and 3.
- `keep_notes` over MCP, which calls `decodeNotes(_:keep: true)`, `readImages` with no current directory and `keepNotes`: step 4.
- The skill's `version-notes.md`: step 5.

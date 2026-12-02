# Step 1 — GitCore contracts

## Goal

GitCore defines the note set that the CLI writes, the app reads and the page receives: what a note is on, its text, the set's limits, its coded form, and the file handoff in Application Support. A `heres://open` URL can name a set, the selection report can carry the current note, and the bridge has a reply for a set.

## Files affected

- `Sources/GitCore/Notes.swift` (new): `NoteAnchor`, `Note`, `NoteSet`, their coded form, and writing, taking and removing sets.
- `Sources/GitCore/OpenTarget.swift`: the `notes` parameter. Its commit, uncommitted, base, file and lines rules move into the validation it shares with `NoteAnchor`.
- `Sources/GitCore/SelectionSnapshot.swift`: `SelectionReport.note` and its validation, coding and `prefix(lines:)`.
- `Sources/GitCore/BridgeReply.swift`: `notes(_:)`.
- `Sources/GitCore/BridgeRequest.swift`: `Params` reports unknown keys, for the coded form's strict decoding.
- `Tests/GitCoreTests/NotesTests.swift` (new), `Tests/GitCoreTests/OpenTargetTests.swift`, `Tests/GitCoreTests/SelectionSnapshotTests.swift`, `Tests/GitCoreTests/BridgeReplyTests.swift`, `Tests/GitCoreTests/BridgeRequestTests.swift`: the tests below.

## Change surface

### Notes

```swift
/// What a note is on: a commit or the uncommitted changes, compared with its first parent, HEAD or `base`, and a file and lines in it.
public struct NoteAnchor: Sendable, Equatable {
    public let commit: CommitHash?
    public let uncommitted: Bool
    public let base: CommitHash?
    public let file: RepoPath?
    public let lines: LineRange?

    /// Validates as `OpenTarget` validates the same fields, and requires a commit or uncommitted.
    public init(commit: CommitHash?, uncommitted: Bool, base: CommitHash?, file: RepoPath?, lines: LineRange?) throws(GitError)
}
```

```swift
/// A note an agent posts: what it is on, and its text in a Markdown subset.
public struct Note: Sendable, Equatable {
    /// The most UTF-16 code units a note's text has.
    public static let maxText = 2_000

    public let anchor: NoteAnchor
    public let text: String

    /// Validates the text with `checkText`.
    public init(anchor: NoteAnchor, text: String) throws(GitError)

    /// Rejects text that is blank or longer than `maxText` UTF-16 code units, naming the field `text`.
    public static func checkText(_ text: String) throws(GitError)
}
```

```swift
/// An agent's notes for a window, in the order the user steps through them, with an optional title.
public struct NoteSet: Sendable, Codable, Equatable {
    public static let version = 1
    public static let maxNotes = 100
    /// The most UTF-16 code units a title has.
    public static let maxTitle = 200

    public let title: String?
    public let notes: [Note]

    /// Validates 1 to `maxNotes` notes, and the title with `checkTitle`.
    public init(title: String?, notes: [Note]) throws(GitError)

    /// Rejects a title that is blank, holds a line break or another control character, or is longer than `maxTitle` UTF-16 code units.
    public static func checkTitle(_ title: String) throws(GitError)

    /// The folder of note sets handed to the app, beside a state file.
    public static func folder(besides fileURL: URL) -> URL

    /// Writes the set to `<UUID>.json` under a new UUID in `folder`, creating the folder, and returns the UUID.
    public func write(to folder: URL) throws(GitError) -> UUID

    /// Reads the set written under `id` and deletes its file, valid or not; throws when it is missing, unreadable, of another version or invalid.
    public static func take(_ id: UUID, from folder: URL) throws(GitError) -> NoteSet

    /// Deletes the file written under `id`, when there is one.
    public static func discard(_ id: UUID, from folder: URL) throws(GitError)

    /// Removes `folder` and the sets in it; a missing folder is fine.
    public static func removeFolder(_ folder: URL) throws(GitError)
}
```

- `NoteAnchor` and `OpenTarget` call one internal validation for the fields they share. So the rules and messages are the same:
  - full hashes;
  - `uncommitted` can't be used with a commit;
  - `base` requires a commit or uncommitted;
  - `file` requires a commit or uncommitted;
  - `lines` requires a file.

  `NoteAnchor` also rejects neither a commit nor uncommitted, as `.invalidRequest(field: "commit", reason: "or uncommitted is required")`.
- **Errors.** Every failure is `.invalidRequest`, so the app's alert shows it as "Invalid …: …":
  - A rule broken inside the set names its field as `notes[<index>].<field>`, `title`, `notes` or `version`, with indices from 0.
  - A file that `take` can't find names `notes`: "no note set was handed over as `<UUID>`; it may have been shown already".
  - A file that can't be read or written names `notes` and gives the system's reason.
- **Text and title.** Lengths are measured in UTF-16 code units, as the page's strings and `json(within:)` measure them. Blank means only whitespace and line breaks. A title with a line break or another control character is rejected.

**Coded form,** version 1, written with sorted keys and plain slashes:

```json
{"version": 1, "title": "…", "notes": [{"commit": "<full hash>", "file": "src/a.js", "lines": {"side": "new", "start": 40, "end": 58}, "text": "…"}]}
```

- `title` is left out when there is none.
- Each note has the keys of `BridgeReply.navigation` for the same fields, plus `text`:
  - `uncommitted: true` only when true;
  - `commit`, `base`, `file` and `lines` only when present;
  - `lines` as `{side, start, end}`.
- Decoding is strict. It rejects:
  - unknown keys at both levels;
  - a version other than 1, naming it: "version 2 isn't one this version of Heres reads";
  - any value that breaks the rules above.

  It reads through `Params`, so error fields carry the `notes[<index>].` prefix.
- **`Params` reports unknown keys:** `func rejectingUnknownKeys(_ known: Set<String>) throws(GitError)` names the first unknown key, in sorted order, as "isn't a field Heres knows". Existing requests don't call it.

```swift
let id = try set.write(to: NoteSet.folder(besides: SelectionSnapshot.fileURL))
```

### `OpenTarget`

- `public let notes: UUID?`. `init` gains `notes: UUID? = nil`.
- `notes` can't be used with a commit, uncommitted, base, file or lines: `.invalidRequest(field: "notes", reason: "can't be used with commit, uncommitted, base, file or lines")`. `background` is allowed with it.
- URL: the `notes` parameter, read with `UUID(uuidString:)`; anything else is "expected a UUID". It is written as the UUID's `uuidString`, after `base` and before `file`, in the existing order of `url`.

### `SelectionReport`

```swift
/// The note the user is on: its number from 1, the set's note count, and its text.
public struct CurrentNote: Sendable, Encodable, Equatable {
    public let number: Int
    public let count: Int
    public let text: String
}

public let note: CurrentNote?
```

- **Params:** `note` is an object `{number, count, text}`, or null or absent for nil.
  - `count` is from 1 to `NoteSet.maxNotes`, and `number` from 1 to `count`.
  - `text` is a string of 1 to `Note.maxText` UTF-16 code units.
  - Errors name `note.number`, `note.count` or `note.text`.
  - A report with a note needs a commit or uncommitted true: `.invalidRequest(field: "note", reason: "needs a commit, or uncommitted true")`.
- **Coding:** `note` is always written, null without one, as the report's other fields are. Files without it read it as nil.
- `prefix(lines:)` keeps the note. `json(within:)` drops lines only, and its doc says so.

### `BridgeReply`

```swift
/// The `takeNavigation` reply for a note set: `{ notes: <the set's coded form> }`.
public static func notes(_ set: NoteSet) -> BridgeReply
```

## Verification

Tests, each at the lowest level that observes it (Swift unit tests, except the file handoff, which uses a temporary folder):

- **`NoteAnchor`:**
  - each kind of place is accepted: a commit; a commit with a file and lines; uncommitted; a commit range; a working-tree range;
  - each rejection carries `OpenTarget`'s field and reason for the same input, checked side by side;
  - neither a commit nor uncommitted is rejected.
- **`Note` and `NoteSet` limits:**
  - text of exactly 2,000 UTF-16 code units is accepted, and 2,001 is rejected; the boundary is checked with a character outside the BMP;
  - blank text is rejected;
  - 0 and 101 notes are rejected;
  - a title of 200 units is accepted; titles of 201 units, blank, or with a line break are rejected.
- **Coded form:**
  - a round trip of a set with each kind of place, a title, and old-side lines;
  - absent fields are left out, and `uncommitted` only appears when true;
  - each note's keys match `BridgeReply.navigation`'s for an `OpenTarget` with the same fields;
  - decoding rejects, naming the field: an unknown key in a note and at the top; a short hash; `lines` without `file`; a `side` other than old or new; version 2; `notes` not an array.
- **The file handoff,** on a temporary folder:
  - `write` creates the folder, and `take` returns an equal set and deletes the file;
  - a second `take` of the same UUID fails naming the UUID;
  - an invalid file is deleted by `take`, which then fails;
  - `discard` deletes a file and ignores a missing one;
  - `removeFolder` removes the folder with files in it, and ignores a missing folder.
- **`OpenTarget`:**
  - `notes=<UUID>` reads and writes back, alone and with `background=1`;
  - it is rejected with `commit`, `uncommitted`, `base`, `file` and `lines`;
  - a malformed UUID is "expected a UUID";
  - existing URLs are unchanged.
- **`SelectionReport`:**
  - a report with a note round-trips;
  - an older file without `note` reads as nil;
  - each rejection: number 0, number past count, count 101, empty text, 2,001 units of text, a note with no commit and uncommitted false;
  - `prefix(lines:)` keeps the note.
- **`BridgeRequest`:** `setSelection` with a note decodes, and an invalid note fails naming `note.number`.
- **`BridgeReply.notes`:** the reply is `{ok: true, data: {notes: …}}`, holding the set's coded form.

Commands: `swift test`.

## Left to later steps

- Writing the mock note set with these types, and the page's use of the coded form: step 2.
- The page reporting `note`: step 3.
- The CLI writing sets, and the app taking them and removing the folder at quit: step 4.

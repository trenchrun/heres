# Step 2 — Reading kept notes

## Goal

The page can read a repository's kept notes:

- which commits have them;
- a commit's sets;
- each image.

It learns at once when a set is kept. Mock mode replays the `app` set's kept notes, with drawn screenshots, and a pure module turns the replies into notes that `notes.js` places.

## Files affected

| File | Change |
|---|---|
| `Sources/GitCore/BridgeRequest.swift` | `versionNotes(VersionNotesRequest)`, decoded from the kinds `versionNoteMarks`, `versionNotes` and `versionNoteImage` |
| `Sources/GitCore/BridgeReply.swift` | `BridgeReply.versionNotes(_:commonDir:in:)`, answering the three from the store |
| `Sources/Heres/Bridge.swift` | Answers the request for the window's repository; the event `versionNotes`; the store folder injected, beside the state file by default |
| `Sources/Heres/VersionNotesWatcher.swift` | New: an FSEvents stream on `version-notes/` reporting which repositories' folders changed |
| `Sources/Heres/AppDelegate.swift` | Creates `version-notes/` and starts the watcher at launch; routes its changes to the windows |
| `Sources/Heres/RepoWindowController.swift` | `versionNotesChanged()`, sending the event to the window's pages |
| `Sources/make-fixtures/main.swift` | The app set's kept sets in a temporary store, with two drawn screenshots and an unreadable set; the Recorder answers the three kinds from it |
| `web/test/fixtures/app.json` | Regenerated with the three kinds' replies |
| `web/js/bridge.js` | The mock's replies for sets without recorded ones, and `?versionNoteImageError` |
| `web/js/version-notes.js` | New pure module: parsing the replies, sets as placed notes, grouping the details' notes by set |
| `Tests/GitCoreTests/BridgeRequestTests.swift` | Decoding and rejections |
| `Tests/GitCoreTests/BridgeReplyTests.swift` | The three replies on a temporary store |
| `Tests/AppTests/VersionNotesWatcherTests.swift` | New: the changed repositories from FSEvents' paths |
| `web/test/version-notes.test.js` | New |
| `CLAUDE.md` | The app's Architecture line: the requests and the watcher |

## Change surface

### Bridge contract

| Kind | Params | Reply data |
|---|---|---|
| `versionNoteMarks` | none | `{marks: [{commit, notes, images, unreadable}]}` |
| `versionNotes` | `{commit}`: a full hash | `{sets: [{id, time, title?, notes: [{file?, lines?: {side, start, end}, text, image?: {name, type, size}}]} \| {id, error}]}` |
| `versionNoteImage` | `{commit, set, name}` | `{type, content}`: `image/png` or `image/jpeg`, and the bytes in base64 |

- **Marks** come from `VersionNotes.marks`, in commit order by hash.
- **Sets** come in `VersionNotes.sets`' order. In a readable set:
  - `time` is seconds since 1970;
  - `title` is left out when there's none;
  - a note's `image` is left out when it has none, and gives the file's name, its kind's MIME type and its size in bytes.

  An unreadable set gives its id and its message.
- **An image:**
  - a missing one fails with `imageGone`;
  - one that can't be read fails with `invalidRequest`, naming the file and the reason.
- **Decoding:**
  - `commit` is a full hash, through `Params.fullHash`;
  - `set` is a UUID string;
  - `name` matches `<set>-<n>.png` or `<set>-<n>.jpg`, with `<n>` from 1 to 100 and `<set>` equal to the `set` param.

  Anything else is `invalidRequest`, naming the field. Unknown keys are rejected.
- **The event** `{type: 'versionNotes'}` goes to every page of a window whose repository's store folder changed.

```swift
/// What a version notes request asks for, for the window's repository.
public enum VersionNotesRequest: Sendable, Equatable { case marks, sets(CommitHash), image(commit: CommitHash, set: UUID, name: String) }

extension BridgeReply {
    /// Answers a version notes request from the store in `folder` for the repository with `commonDir`.
    public static func versionNotes(_ request: VersionNotesRequest, commonDir: String, in folder: URL) -> BridgeReply
}
```

Example call site, in `Bridge.swift`:

```swift
case .versionNotes(let request):
    return BridgeReply.versionNotes(request, commonDir: client.repo.commonDir, in: versionNotesFolder)
```

Store reads are file reads of at most 10 MiB, so the bridge runs them as it runs its other quick reads. A window of a folder with a Heres history gets empty marks, since the CLI keeps no sets there.

### The watcher

```swift
/// Watches `version-notes/` with FSEvents and reports the repository folders whose files changed.
@MainActor final class VersionNotesWatcher {
    init(folder: URL, onChange: @escaping (VersionNotesChange) -> Void)
    func start() -> Bool
    func stop()
    /// The repository ids, the first path component under `folder`, of the changed paths; `.all` when FSEvents dropped events.
    nonisolated static func change(paths: [String], dropped: Bool, under folder: URL) -> VersionNotesChange
}

enum VersionNotesChange: Equatable { case repositories(Set<String>), all }
```

- The stream uses file events and a latency of 0.2 s, so a set's images and its file arrive as one change.
- `AppDelegate`, at launch:
  1. creates `version-notes/` beside the state file;
  2. starts the watcher, logging with `NSLog` when either fails;
  3. on a change, calls `versionNotesChanged()` on each window whose key's `KeptVersions.folderID` is among the ids, or on every window for `.all`.

### Fixtures

`recordApp` writes kept sets into a temporary store folder before recording. Their ids are fixed UUIDs and their times are fixed, a minute after their commit's author date, so `app.json` stays stable.

| Commit | Set |
|---|---|
| Friendlier renewal reminder | title "Renewal reminder": a note with the reminder screen's screenshot, "The reminder now leads with the good news and asks before renewing."; a note on `server/reminders.py`, on the line of the email's new subject, which `recordApp` finds in the commit's file, whose text is an example email in a fenced code block; a note "Checks: the 12 reminder tests pass." |
| Friendlier renewal reminder | an unreadable set: a set file of version 2, written as raw JSON |
| Add German translations | no title: a note with the German screen's screenshot, "The renewal screen in German." |

- **The two screenshots** are 390×844 PNGs, drawn with Core Graphics and encoded with ImageIO.
  - They hold shapes only: a header bar, bars standing for lines of text, and a button.
  - The colors differ, so the two can be told apart. With no text, the bytes don't depend on the macOS version's fonts.
- **The Recorder** takes the store folder. It answers the three kinds through `BridgeReply.versionNotes`, as the bridge does, and records:
  - `versionNoteMarks`;
  - `versionNotes` for each marked commit;
  - `versionNoteImage` for each image of their readable sets.
- Only `app.json` changes when `swift run make-fixtures` runs.

### Mock bridge

- Recorded replies answer as today.
- A set without a recorded reply gets:
  - `{marks: []}` for `versionNoteMarks`;
  - `{sets: []}` for `versionNotes`;
  - `imageGone` for `versionNoteImage`.
- `?versionNoteImageError` makes every `versionNoteImage` fail with `imageGone`.

### `version-notes.js`

```js
/** @typedef {{ commit: string, notes: number, images: number, unreadable: number }} Mark */
/** @typedef {{ name: string, type: 'image/png' | 'image/jpeg', size: number }} ImageRef */
/** @typedef {{ kept: true, commit: string, file?: string, lines?: { side: 'old' | 'new', start: number, end: number }, text: string,
               image: ImageRef | null, set: string, index: number }} KeptNote */
/** @typedef {{ kind: 'set', id: string, time: number, title: string | null, notes: KeptNote[] } | { kind: 'unreadable', id: string, error: string }} KeptSet */

export function parseMarks(data)         // → Map<commit, Mark>
export function parseSets(data, commit)  // → KeptSet[], in reply order; each note carries `commit`, its set's id and its 0-based index
export function keptNotes(sets)          // → KeptNote[]: the readable sets' notes in order, which notesOn, notesByPane and placeNotes take
export function detailsGroups(sets, entries) // → { set: KeptSet, notes: { note, unchanged }[] }[]: notesByPane's details entries by set, with unreadable sets, in set order
export function imageKey(note)           // → `${commit}/${set}/${name}`, the page's cache key for a note's image
```

- The parsers reject malformed replies with an error naming the field and what was expected, as `parse.js`' parsers do. Examples are a short hash, a negative count, an unknown image type, or `lines` without `file`.
- `kept: true` tells the views' card builder to draw a kept note's card. Kept notes have no `number`, so the current-note logic passes them by.
- `detailsGroups` drops a readable set with no details entries. It keeps every unreadable set.

## Verification

- `swift test --filter BridgeRequestTests`: each kind decodes, and rejects a short hash, a set that isn't a UUID, a name for another set, `<n>` 0 or 101, another extension, and unknown keys.
- `swift test --filter BridgeReplyTests`, on a temporary store:
  - each reply's shape, with titles, files, lines and images present and absent;
  - an unreadable set's entry;
  - `imageGone` for a deleted image;
  - empty marks for a repository with no folder.
- `swift test --filter VersionNotesWatcherTests`: `change` gives one id per repository folder, ignores paths outside the folder and the folder itself, and gives `.all` when events were dropped.
- `swift run make-fixtures`: `app.json` gains the replies, and every other fixture is unchanged. A second run leaves `app.json` unchanged.
- `node --test web/test/version-notes.test.js`, on `app.json`'s recorded replies:
  - the parsers, on the recorded replies and on malformed ones;
  - `keptNotes` with `notes.js`' `notesOn`, `notesByPane` and `placeNotes`: a note without a file goes to the details, one on a listed file goes to its file, one with lines goes under its row, and one on an unlisted file goes to the details as unchanged;
  - `detailsGroups`' order and the unreadable set;
  - `imageKey`.
- `node --test 'web/test/**/*.test.js'` and `swift test`.

## Left to later steps

- Drawing kept notes, images and the marker, loading them in `main.js`, and reloading on the event: step 3. The event reaches the page in this step, but nothing listens yet.

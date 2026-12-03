# Step 1 — GitCore and app state

## Goal

The contracts every later step relies on:
- a review and its comments, with their coded form;
- the review's place in the state file;
- the agent's replies as a file handed to the app;
- the `replies` URL parameter;
- and the bridge requests that save, send and take a review.

The app stores what the page sends and queues replies for it.

## Files affected

- `Sources/GitCore/Review.swift` (new): `ReviewReply`, `ReviewComment`, `SentReview`, `Review` and `ReviewReplies`, with their coded forms and limits.
- `Sources/GitCore/HandoffFiles.swift` (new): the files handed from the CLI to the app under a UUID: written, taken once, discarded, folder removed.
- `Sources/GitCore/Notes.swift`: `NoteSet`'s write, take, discard and folder removal go through `HandoffFiles`, with the same messages.
- `Sources/GitCore/SelectionSnapshot.swift`: `WindowSelection.review`; `printed` and `json(within:)`; `SelectionReport.empty`.
- `Sources/GitCore/OpenTarget.swift`: the `replies` parameter.
- `Sources/GitCore/BridgeRequest.swift`: `setReview`, `sendReview` and `takeReplies`, and their size cap.
- `Sources/GitCore/BridgeReply.swift`: the `takeReplies` reply.
- `Sources/Heres/SelectionStore.swift`: keeps a window's review beside its report and Send.
- `Sources/Heres/Bridge.swift`: answers the three requests, keeps the unsent count, queues replies and sends the `replies` event.
- Tests:
  - `Tests/GitCoreTests/ReviewTests.swift` (new);
  - `SelectionSnapshotTests.swift`, `OpenTargetTests.swift`, `BridgeRequestTests.swift` and `BridgeReplyTests.swift`;
  - `Tests/AppTests/SelectionStoreTests.swift`.

## Change surface

### Review types (`Review.swift`)

```swift
/// The agent's latest reply to a comment: its text, and whether the comment was addressed.
public struct ReviewReply: Sendable, Equatable {
    public let text: String
    public let addressed: Bool
    public init(text: String, addressed: Bool) throws(GitError)
}

/// A sent comment: its number, its place, the diff lines it quotes, its text, and the agent's reply; encoded in its coded form.
public struct ReviewComment: Sendable, Encodable, Equatable {
    public let number: Int
    public let anchor: NoteAnchor
    public let diffLines: [SelectionReport.Line]
    public let text: String
    public let reply: ReviewReply?
    public init(number: Int, anchor: NoteAnchor, diffLines: [SelectionReport.Line], text: String, reply: ReviewReply?) throws(GitError)
}

/// A Send Review: its id, when it was sent, and the numbers of the comments it carried.
public struct SentReview: Sendable, Equatable {
    public let id: UUID
    public let at: Date
    public let comments: [Int]
}

/// A window's review: its id, the comments sent so far, numbered 1 to N, and the latest Send Review.
public struct Review: Sendable, Codable, Equatable {
    public static let maxComments = 100
    public let id: UUID
    public let comments: [ReviewComment]
    public let sent: SentReview?
    public init(id: UUID, comments: [ReviewComment], sent: SentReview?) throws(GitError)
}

/// An agent's replies to a review's comments, handed from the CLI to the app as a note set is.
public struct ReviewReplies: Sendable, Codable, Equatable {
    public static let version = 1
    public static let maxReplies = 100
    public struct Reply: Sendable, Equatable {
        public let comment: Int
        public let reply: ReviewReply
    }
    public let review: UUID
    public let replies: [Reply]
    public init(review: UUID, replies: [Reply]) throws(GitError)
    public static func folder(besides fileURL: URL) -> URL
    public func write(to folder: URL) throws(GitError) -> UUID
    public static func take(_ id: UUID, from folder: URL) throws(GitError) -> ReviewReplies
    public static func discard(_ id: UUID, from folder: URL) throws(GitError)
    public static func removeFolder(_ folder: URL) throws(GitError)
}
```

Rules. Each broken rule throws `invalidRequest` naming its field:
- **`ReviewReply`:** the text follows `Note.checkText`: not blank, at most 2,000 UTF-16 code units.
- **`ReviewComment`:**
  - `number` is at least 1.
  - The anchor has a file. A comment without one is rejected on `file` as "is required for a comment".
  - `diffLines` holds 1 to `SelectionReport.maxLines` (400) lines with `lines`, and none without.
  - The text follows `Note.checkText`.
- **`SentReview`:** `comments` is not empty and has no repeats. `Review` checks it against its comments.
- **`Review`:**
  - It has 1 to 100 comments, numbered 1 to N in order.
  - `sent.comments` names only numbers it has.
- **`ReviewReplies`:**
  - It has 1 to 100 replies.
  - Their comment numbers are at least 1 and distinct.
- **Folder:** `ReviewReplies.folder(besides:)` is `replies/` beside the state file.

Coded forms are strict: unknown keys, wrong types and broken rules are rejected, with fields named as `comments[2].lines.start`. Absent fields are left out.
- **A comment:** `{number, commit?, uncommitted?, base?, file, lines?: {side, start, end}, diffLines?: [{kind, old, new, text}], text, reply?: {text, addressed}}`.
  - The place keys are `BridgeReply.place`'s.
  - `diffLines` entries are coded as `SelectionReport.Line` and read with its rules.
- **A review:** `{id, comments: [...], sent?: {id, at, comments: [<number>]}}`. `at` is an ISO 8601 UTC time with whole seconds, as `SentSelection.at`. UUIDs encode as `uuidString` (uppercase).
- **Replies:** `{version: 1, review, replies: [{comment, text, addressed}]}`. Another version is rejected, naming it, as `NoteSet` does.

### Handoff files (`HandoffFiles.swift`)

```swift
/// Files the CLI hands the app under a UUID in a folder beside the state file: written once, then read and deleted.
enum HandoffFiles {
    static func write(_ value: some Encodable, to folder: URL, field: String, name: String) throws(GitError) -> UUID
    static func take(_ id: UUID, from folder: URL, field: String, name: String) throws(GitError) -> [String: JSONValue]
    static func discard(_ id: UUID, from folder: URL, field: String) throws(GitError)
    static func removeFolder(_ folder: URL, field: String) throws(GitError)
}
```

- `field` is the field errors name, and `name` the thing in messages, such as "note set" or "reply set".
- `take` reads the file, deletes it valid or not, and returns its JSON object. It fails when the file is missing, unreadable or not an object.
- `NoteSet`'s messages stay word for word, so `NotesTests` passes unchanged.

```swift
let id = try replies.write(to: ReviewReplies.folder(besides: SelectionSnapshot.fileURL))
```

### State file (`SelectionSnapshot.swift`)

- **`review`:** `WindowSelection` gains `public let review: Review?`, coded under `review` beside `sent`. Older files read it as nil. The initializer gains `review: Review? = nil`.
- **`printed`:** leaves `review` out, as it does `commonDir` and `sent`.
- **`json(within:)`:** carries `review` through unchanged. Only lines are dropped, as today.
- **`SelectionReport.empty`:** a static report with no commit, parent, file or lines. It is used for a window that sets a review before its first report.

### URL (`OpenTarget.swift`)

- **The parameter:** `replies=<UUID>`, as `public let replies: UUID?`. The initializer gains `replies: UUID? = nil`.
- **Validation:** it can't be used with `commit`, `uncommitted`, `base`, `notes`, `file` or `lines`. It must parse as a UUID; otherwise the error is "expected a UUID".
- **The url:** written after `notes`, and before `background`.

### Bridge requests (`BridgeRequest.swift`, `BridgeReply.swift`)

```swift
case setReview(Review?, unsent: Int), sendReview(Review, sent: [Int], unsent: Int), takeReplies
/// The largest `setReview` and `sendReview` params, in bytes once encoded as JSON.
public static let reviewLimit = 4 << 20
```

- **`setReview {review: <review> | null, drafts}`:** `review` is the coded review without `sent`, and `sent` in it is rejected with "is set by Heres". `drafts` is a whole number, 0 or more.
- **`sendReview {review, sent: [<number>], drafts}`:**
  - `review` is required, with the same rule.
  - `sent` is a non-empty array of distinct numbers that `review` has. Its error names `sent`.
- **Size:** params over `reviewLimit` once encoded are rejected with "is over 4 MiB once encoded".
- **`takeReplies`** takes no params. Its reply is `BridgeReply.replies(_:)`: `{replies: [{review, replies: [{comment, text, addressed}]}]}`, in arrival order, without `version`.

```swift
public static func replies(_ batches: [ReviewReplies]) -> BridgeReply
```

### App (`SelectionStore.swift`, `Bridge.swift`)

```swift
/// Keeps a window's sent review, or drops it for nil, and rewrites the file; the review's `sent` is kept while its id is unchanged.
func updateReview(_ review: Review?, for key: RepoKey, commonDir: String) throws
/// Keeps a window's review with a new Send Review carrying the comments numbered `sent`, and rewrites the file.
func sendReview(_ review: Review, sent: [Int], for key: RepoKey, commonDir: String, id: UUID, at: Date) throws
```

**`SelectionStore`:**
- `update` keeps the window's `review`, as it keeps `sent`. `send` keeps it too.
- `updateReview` and `sendReview` keep the window's report and Send. A window without an entry gets `SelectionReport.empty`.
- `updateReview` with a review whose id differs from the stored one stores it without a `sent`.

**`Bridge`:**
- **The two review requests:**
  - `setReview` and `sendReview` store through the store, keyed and with the common dir as `setSelection` is. Both are ignored after `close()`.
  - A failed write replies `reviewFailed` with the error's description.
  - `sendReview` passes `UUID()` and `Date()`.
  - Both set `private(set) var unsentComments: Int` from `drafts`. Step 4 reads it before a close or quit.
- **Replies:**
  - `func queueReplies(_ replies: ReviewReplies)` appends to the pending replies and sends the new event `.replies` (`{"type": "replies"}`).
  - `takeReplies` returns the pending replies and clears them. Unlike a navigation, replies accumulate until taken.

```swift
try selections.sendReview(review, sent: sent, for: key, commonDir: client.repo.commonDir, id: UUID(), at: Date())
```

## Verification

Tests first, following the `tdd` skill. Run `swift test`.

- **`ReviewTests`:**
  - each rule above, accepted at its limits and rejected past them, with the field named;
  - coded round trips of a review with each kind of place, with and without lines, a reply and a `sent`;
  - unknown keys rejected at each level, and a comment without `file`;
  - `ReviewReplies`: coding and its version, written and taken once, a second take naming the missing file, an invalid file deleted, discard, and folder removal on a temporary folder.
- **`NotesTests`:** passes unchanged after the move to `HandoffFiles`.
- **`SelectionSnapshotTests`:**
  - a window with `review` round-trips;
  - a file without `review` reads as nil;
  - `printed` leaves it out;
  - `json(within:)` keeps it while dropping lines.
- **`OpenTargetTests`:**
  - `replies` read and written;
  - rejected beside each excluded parameter, and when it isn't a UUID;
  - `background` allowed with it.
- **`BridgeRequestTests`:**
  - both review requests decode, and `null` reads as no review;
  - `sent` inside `review` is rejected;
  - `sent` numbers that are empty, repeated or unknown are rejected;
  - a negative `drafts` is rejected, and params over the cap.
- **`BridgeReplyTests`:** the replies reply's shape, empty and with two batches.
- **`SelectionStoreTests`:**
  - a review is written beside the report and kept by later `update` and `send` calls;
  - `sendReview` writes its `sent`, and a second replaces it;
  - `updateReview` keeps `sent` for the same id, drops it for another, and removes the review for nil;
  - a review before any report writes the empty report.

The `Bridge` handlers are covered by the store and request tests, and by step 4's launches. The Heres target has no WebKit test harness.

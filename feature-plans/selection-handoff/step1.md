# Step 1: Send in the app and the page

## Goal

Edit ▸ Send Selection to Agent (⌘↩) records the key window's selection as a Send in the state file: a UUID, a time and the report, beside the window's repository common dir. `heres selection` keeps printing the format agents read today. Steps 2 and 3 add the readers.

## Files affected

- `Sources/GitCore/SelectionSnapshot.swift`: `commonDir` and `sent` on `WindowSelection`, `SentSelection`, the delivered folder's location, the printed form.
- `Sources/GitCore/BridgeRequest.swift`: the `sendSelection` request.
- `Sources/Heres/SelectionStore.swift`: windows keep their common dir and latest Send; `send`; `reset` and `deleteFile` remove the delivered folder.
- `Sources/Heres/Bridge.swift`: the `sendSelection` event and request; `setSelection` passes the common dir.
- `Sources/Heres/RepoWindowController.swift`: the menu command's action.
- `Sources/Heres/MainMenu.swift`: the menu item.
- `Sources/heres-cli/CLI.swift`: `printSelection` prints the printed form.
- `web/js/main.js`: the command, the request and the notices.
- `web/js/bridge.js`: the mock `sendSelection`, and `?sendError`.
- Tests: `Tests/GitCoreTests/SelectionSnapshotTests.swift`, `Tests/GitCoreTests/BridgeRequestTests.swift`, `Tests/AppTests/SelectionStoreTests.swift`, `Tests/CLITests/CLITests.swift`, `web/test/bridge.test.js`.

## Change surface

### State file (GitCore)

```swift
/// One window's selection: its repo's top level, the page's report, and the repo's common dir and latest Send.
/// It is coded as one object, the report's fields beside `repo`.
public struct WindowSelection: Sendable, Codable, Equatable {
    public let repo: String
    /// The repo's git common dir, shared by its worktrees; nil in older files and in printed output.
    public let commonDir: String?
    public let report: SelectionReport
    /// The window's latest Send; nil without one and in printed output.
    public let sent: SentSelection?

    public init(repo: String, commonDir: String? = nil, report: SelectionReport, sent: SentSelection? = nil)
}

/// A selection the user sent to agents: its id, when it was sent, and the report as sent.
public struct SentSelection: Sendable, Codable, Equatable {
    public let id: UUID
    public let at: Date
    public let report: SelectionReport

    public init(id: UUID, at: Date, report: SelectionReport)
}

extension SelectionSnapshot {
    /// The folder of delivered-Send markers beside a state file.
    public static func deliveredFolder(besides fileURL: URL) -> URL

    /// The snapshot as the CLI prints it: each window's repo and report, without `commonDir` and `sent`.
    public var printed: SelectionSnapshot
}
```

**Coding:**
- The version stays 1.
- A window writes `commonDir` and `sent` only when they are non-nil. A missing or null key reads as nil, so files from before this step decode.
- `sent` is one object: `id` (the UUID's string), `at`, and the report's fields beside them, as `WindowSelection` holds `repo` beside them.
  - `at` is an ISO 8601 UTC time with whole seconds, such as `2026-12-01T14:03:22Z`. It is written as that string whatever the encoder's date strategy is.
- An invalid `id`, `at` or report in `sent` rejects the file with a `DecodingError` naming the field, as an invalid window report does today.
- `deliveredFolder(besides:)` is the `delivered` folder in the state file's folder.

Example window in the file:

```json
{"repo": "/Users/me/src/app", "commonDir": "/Users/me/src/app/.git", "commit": "…", "parent": "…", "file": null, "lines": [], "truncated": false,
 "sent": {"id": "8F0C2D4E-…", "at": "2026-12-01T14:03:22Z", "commit": "…", "parent": "…", "file": null, "lines": [], "truncated": false}}
```

### Bridge request

`sendSelection` takes the same params as `setSelection`, decodes through `SelectionReport(params:)` and has the same 256 KB limit.

```swift
case setSelection(SelectionReport), sendSelection(SelectionReport), action(RepoAction)
```

### Store (`SelectionStore`)

```swift
/// Keeps a window's report and rewrites the file, throwing when it can't be written.
func update(_ report: SelectionReport, for key: RepoKey, commonDir: String) throws

/// Keeps a window's report as its selection and as its latest Send, replacing an earlier Send, and rewrites the file.
func send(_ report: SelectionReport, for key: RepoKey, commonDir: String, id: UUID, at: Date) throws

try selections.send(report, for: RepoKey(root: client.repo.root), commonDir: client.repo.commonDir, id: UUID(), at: Date())
```

- `update` keeps the window's Send.
- `send` places a window that hasn't reported yet last, as `update` does.
- `remove` drops the window's Send along with its report.
- `reset()` and `deleteFile()` also remove the delivered folder, `SelectionSnapshot.deliveredFolder(besides: fileURL)`.
  - A missing folder is fine.
  - Any other failure is logged, as it is for the file.

### Bridge (`Bridge.swift`)

- `Event.sendSelection` sends `{"type": "command", "name": "sendSelection"}`.
- `.setSelection(report)` passes `client.repo.commonDir` to `update`.
- `.sendSelection(report)`:
  - Ignored with success after the window closes, as `setSelection` is.
  - Otherwise calls `send` with a new `UUID()` and `Date()`.
  - A write failure replies `selectionFailed` with the error's message.

### Window controller and menu

```swift
/// Asks the page to send its selection to agents.
@objc func sendSelection(_ sender: Any?)
```

- The Edit menu gains "Send Selection to Agent", key equivalent ⌘↩ (`"\r"`), in its own group between Select All and Find….
- With no repo window key, the responder chain finds no target, so the item is disabled.

### Page (`main.js`)

The `sendSelection` command event does one of the following:

| State | Behaviour |
|---|---|
| No commit selected (`state.report.commit` is null) | Sends nothing. Notice: "Select a commit to send it to your agent." |
| A commit selected | Cancels the pending debounced share and sends a copy of `state.report` with `sendSelection`, so lines selected in the last 300 ms are included. |
| …the request succeeds | Takes the sent report as the last shared one, so the debounce doesn't send it again, and clears a share failure's notice. Notice: "Selection sent to your agent." It clears when the page next reports a changed selection, or when another notice replaces it. |
| …the request fails | Notice: "Your selection couldn't be sent: <message>". |

### Mock bridge (`bridge.js`)

- `sendSelection` replies `{}` and keeps a copy of its params as `globalThis.heres.lastSent`, for review in the console.
- With `?sendError` in the URL, `sendSelection` fails with code `selectionFailed` and a fixed message.

### CLI

`printSelection` prints the snapshot's `printed` form, so `heres selection`'s output stays as the skill documents it.

## Verification

**Tests to add:**
- `SelectionSnapshotTests`:
  - A window with a common dir and a Send round-trips. Use a whole-second `at`.
  - A Send codes as one object with `id`, `at` as `2026-12-01T14:03:22Z`, and the report's fields.
  - A file without `commonDir` and `sent` decodes them as nil.
  - A Send with an invalid `at`, and one with an invalid `id`, are rejected.
  - `printed` drops `commonDir` and `sent` and keeps everything else.
  - `deliveredFolder(besides:)` is `delivered` beside the file.
- `BridgeRequestTests`: `sendSelection` decodes the report, and params over 256 KB are rejected.
- `SelectionStoreTests`:
  - A Send is written as the window's selection, with its Send and common dir.
  - A second Send replaces the first.
  - An update keeps the Send.
  - `reset()` and `deleteFile()` remove the delivered folder.
- `PrintSelectionTests`: a file with `commonDir` and `sent` prints without them. Compare the decoded output, not the text: step 2 changes the format.
- `bridge.test.js`: the mock `sendSelection` replies with nothing and keeps `heres.lastSent`; with `?sendError` it fails with `selectionFailed`.

**Tests to update:** the existing `SelectionStoreTests` calls to `update` gain a `commonDir` argument. Their expectations are unchanged.

**Commands:** `swift test` and `node --test 'web/test/**/*.test.js'`.

**Mock mode** (`scripts/dev.sh`, in Safari): send with `heres.onEvent({type: 'command', name: 'sendSelection'})` in the console.
1. On `?mock`, select "Edit main", a file and some diff lines, then send. Check the notice, and that `heres.lastSent` matches `heres.lastSelection` once the debounce has passed. Select another line: the notice clears.
2. On `?mock&sendError`: the failure notice shows.
3. On `?mock=none`, which has no fixture set, so no commit is ever selected: the "Select a commit" notice shows.

**Launch,** asked first: `scripts/build.sh debug`, then open `build/Heres.app` on this repo. Quit it afterwards.
1. Press ⌘↩ three times, with focus in the log, then right after selecting diff lines, then in the search field. Each time, `selection.json` in Heres' Application Support folder shows the window's `sent` with a new `id`, and `commonDir`.
2. `build/Heres.app/Contents/Helpers/heres selection` prints no `sent` or `commonDir`.
3. If ⌘↩ doesn't reach the menu from the web view, stop for a decision.

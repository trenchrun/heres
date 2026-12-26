# Step 1: Sending through `claude`

## Goal

The app can queue a message into a Claude cloud session with the user's `claude`, and open a session in the browser. No view uses it yet.

## Files affected

- `Sources/GitCore/Values.swift`: `CloudSession`.
- `Sources/GitCore/BridgeRequest.swift`: the three requests and the message's limit.
- `Sources/Heres/ClaudeCode.swift`: the send, its failures, and stdin for a run.
- `Sources/Heres/Bridge.swift`: the requests' answers.
- `Sources/Heres/WorktreePage.swift`, `RepoWindowController.swift`, `AppDelegate.swift`: pass the bridge the `claude` candidates and runner that `SetupServices` holds.
- `Sources/make-fixtures/main.swift`: the requests among those it doesn't record.
- Tests: `ValuesTests`, `BridgeRequestTests`, `ClaudeCodeTests`.
- README (Privacy), `CLAUDE.md` (the `claude` commands the app runs, and that comments reach Anthropic through them).

## Change surface

```swift
/// A claude.ai cloud session's id: `session_` and 10 to 64 ASCII letters and digits.
public struct CloudSession: Sendable, Hashable {
    public let value: String
    public var url: URL { get }  // https://claude.ai/code/<value>
    public init(_ raw: String) throws(GitError)
}
```

In `BridgeRequest`:

```swift
case claudeCommand, sendToCloud(CloudSession, message: String), openCloudSession(CloudSession)
public static let cloudMessageLimit = 256 << 10  // UTF-8 bytes
```

In `ClaudeCode`, and `ClaudeRunner`'s new form:

```swift
func send(_ message: String, to session: CloudSession) async throws(CloudSendError)

enum CloudSendError: Error, Equatable {
    case sessionGone(String), unknown, failed(String)
}

func run(_ arguments: [String], input: String?, timeout: Duration) async throws(SetupError) -> ClaudeRun
```

```swift
try await ClaudeCode(runner: runner).send(message, to: session)
```

The requests reject unknown keys, an invalid id, and a message that is blank or over the limit.

**The command:** `claude -p --cloud <session> --output-format json`, the message on stdin, 60 seconds.

| Outcome | Result |
|---|---|
| exit 0, and stdout's JSON has `ok: true` | sent |
| `ok: false`, `error` starting `Session not found` or containing `is archived` | `sessionGone(error)` |
| `ok: false` with any other `error` | `failed(error)` |
| nonzero exit without that JSON | `failed` with stderr, without its `Error: ` prefix, or the exit code when it is empty |
| exit 0 without that JSON | `failed`, saying what Heres expected |
| past 60 seconds | `unknown` |

A timeout must stay distinguishable from a launch failure on its way out of the runner.

**Stdin.** The input comes from a file in the temporary directory, readable by the user only and removed once the run ends, whatever its outcome. So a long message can't block on a full pipe, and an early exit can't raise SIGPIPE. Runs without input keep an empty stdin.

**Bridge replies.** Codes are `claudeNotFound`, `cloudSessionGone`, `cloudSendUnknown` and `cloudSendFailed`. The message is Claude Code's reason; for `claudeNotFound`, the places looked in; for `cloudSendUnknown`, "Claude Code took too long, so the comments may have arrived." `claudeCommand` only looks for the file. `openCloudSession` fails with `openFailed` when the browser doesn't open.

## Verified by

- `swift test --filter ValuesTests`: valid ids, and a wrong prefix, length, a slash, a space, a leading `-` and non-ASCII letters rejected; the address.
- `swift test --filter BridgeRequestTests`: each request, and each rejection.
- `swift test --filter ClaudeCodeTests`: each row of the table through a scripted runner, with the exact arguments and input; a run of `/bin/cat` that returns 1 MB of input whole; a run of `/usr/bin/true` with the same input that ends normally; the input file gone after both.
- `scripts/build.sh debug`.

No test contacts claude.ai.

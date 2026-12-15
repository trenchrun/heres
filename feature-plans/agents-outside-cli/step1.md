# Step 1 — MCP for agents outside Claude Code

## Goal

An MCP agent without a project folder, such as Claude's desktop app, reads the user's review when told "Check my Heres comments". It sees each comment's screenshot as an image, and isn't offered tools its client can't finish. Claude Code's sessions keep today's tools and behaviour.

## Files affected

- `Sources/heres-cli/MCPServer.swift`: the client recorded at `initialize`, the desktop app's tools and capabilities, and content blocks in results.
- `Sources/heres-cli/MCPTools.swift`: the client in the call context; the review tools' repository rule; the new descriptions and instructions; `read_screenshot` in the reviews group.
- `Sources/heres-cli/MCPScreenshot.swift` (new): finding a comment's screenshot, the path's checks, and the JPEG.
- `Sources/heres-cli/ReviewOutput.swift`: the most recent window's repository, and an unprinted `commonDir` on `ReviewEntry`.
- `Sources/heres-cli/SendWait.swift`: `waitForReview` for any repository.
- `Sources/GitCore/AgentSettings.swift`: `AgentCosts.mcpScreenshotBytes`.
- `Tests/CLITests/MCPServerTests.swift`, `Tests/CLITests/MCPToolsTests.swift`, `Tests/CLITests/WaitTests.swift`, `Tests/CLITests/MCPScreenshotTests.swift` (new).
- `docs/mcp.md`: reviews without a project folder, Claude's desktop app, `read_screenshot`.
- `CLAUDE.md`: Architecture's heres-cli line gains `read_screenshot` and the desktop app's tools.

## Change surface

**The client,** recorded at `initialize` from `clientInfo.name`, and passed to each call:

```swift
enum MCPClient: Equatable, Sendable {
    case claudeCode      // "claude-code"
    case claudeDesktop   // "claude-ai": Claude's desktop app, its chat and Cowork
    case other
}

struct MCPCallContext: Sendable {
    let environment: MCPEnvironment
    let client: MCPClient
    let progress: @Sendable (_ progress: Double, _ total: Double?, _ message: String?) async -> Void
}
```

`MCPServer.claudeDesktopClient = "claude-ai"` sits beside `claudeCodeClient`. Task commits' rule keeps using `claudeCode`.

**What Claude's desktop app is offered.** For `claudeDesktop`:

- `tools/list` leaves out `wait_for_selection` and `wait_for_review`, and the push group (`take_send`), whatever the settings say.
- `capabilities` has no `experimental.claude/channel`, and no Send is watched.
- The instructions leave out the wait tools and the push part, through a new parameter:

  ```swift
  static func mcpInstructions(groups: Set<MCPToolGroup>, links: Bool, taskCommits: Bool = false, waits: Bool = true) -> String
  ```

Every other client is offered what it is today.

**Content blocks.** A result carries text, or text and images:

```swift
enum MCPContent: Equatable, Sendable {
    case text(String)
    case image(Data, mimeType: String)
}

enum MCPCallOutcome: Equatable {
    case result(content: [MCPContent], isError: Bool)
    case cancelled
}
```

- On the wire, `.text` is `{"type": "text", "text": …}`, and `.image` is `{"type": "image", "data": <base64>, "mimeType": …}`.
- Every existing tool returns one text block, as now.

**The review tools' repository.** This is a decision. `read_reviews` and `wait_for_review` pick it in this order:

1. **`repo` given:** its repository or history, as now. A folder outside both is an error, as now.
2. **No `repo`, client not `claudeDesktop`, default folder in a repository or history:** that one, as now.
3. **Otherwise, `read_reviews`:** the repository of the first window in the state file whose review has the comments asked for: those without a reply, or any with `all`. Windows are listed most recently focused first. That repository's windows are then read as in case 2. With no such window, the result is `{"reviews":[],"version":1}`.
4. **Otherwise, `wait_for_review`:** the next Send Review from any window, after the call starts. Its instructions are its own repository's.

Each case first requires Heres to be running, as now.

```swift
extension CLI {
    /// The common dir of the most recently focused window whose review has comments `comments` picks; nil when none has.
    static func recentReviewCommonDir(in snapshot: SelectionSnapshot, comments: (Review) -> [ReviewComment]) -> String?

    /// Waits for a Send Review in the repository with `commonDir`, or in any repository for nil; nil on timeout or cancellation.
    static func waitForReview(
        fileURL: URL, commonDir: String?, timeout: Duration, isAppRunning: @escaping @Sendable () -> Bool, pollInterval: Duration = .seconds(1)
    ) async throws(CLIError) -> ReviewEntry?
}
```

```swift
let commonDir = CLI.recentReviewCommonDir(in: snapshot, comments: all ? \.comments : \.unrepliedComments)
```

- `ReviewEntry` gains an unprinted `commonDir`, the window's, so a wait across repositories finds its instructions.
- `heres review` and its wait keep passing a common dir.

**The texts.** These are decisions. The caps stay, `AgentCosts.mcpInstructions` and `AgentCosts.mcpToolGroup`. When the new text doesn't fit, the existing text of the same group gets shorter.

- **`read_reviews`' description:**
  - "Call it when the user refers to their review in Heres" becomes "Call it when the user asks you to check their Heres comments, or refers to their review in Heres".
  - It gains: "Without repo, in a session whose folder isn't in a repository, it reads the repository of the most recently used Heres window with such comments."
  - The `screenshot` field reads: "screenshot, the path of a PNG of what they saw, to look at before fixing: read the file, or call read_screenshot".
- **The instructions' reviews part:** "- When the user asks you to check their Heres comments, call `read_reviews`." Then, only when `waits`: "When they will review in Heres, tell them to press ⇧⌘↩ to send a review, then call `wait_for_review`." Then today's sentences, with "read each `screenshot`" becoming "look at each `screenshot`: read the file, or call `read_screenshot`".
- **The selection part without `waits`:** only its first bullet.

**`read_screenshot`,** in the reviews group, after `read_reviews`:

| Field | Value |
|---|---|
| `name`, `title` | `read_screenshot`, "Read a screenshot from Heres" |
| `description` | "Returns what the user saw when they wrote a review comment: its screenshot, as a JPEG image. Call it for each comment with a screenshot when you can't read the screenshot's file, before fixing that comment." |
| `inputSchema` | `review`: string, "The review's id, as read_reviews or wait_for_review returns it."; `comment`: integer, minimum 1, "The comment's number."; both required; no other keys |
| `annotations` | `readOnlyHint` true, `destructiveHint` false, `openWorldHint` false |
| result | `.text("Comment <n>'s screenshot:")`, then `.image(<JPEG>, mimeType: "image/jpeg")` |

**Where it reads,** and its refusals. Each refusal is an `isError` text, and nothing is read for it:

| Case | Message |
|---|---|
| Heres isn't running | "Heres isn't running." |
| No window's review has the id | "No review <id> is open in Heres." |
| The review has no comment with the number | "Comment <n> isn't in review <id>." |
| The comment has no `screenshot` | "Comment <n> has no screenshot." |
| The path isn't a file named `<UUID>.png` directly in `screenshots/` beside the state file, or it is a symbolic link | "Comment <n>'s screenshot isn't in Heres' screenshots folder, so it isn't read." |
| The file is missing | "Comment <n>'s screenshot is gone: Heres deletes screenshots when their review or window closes." |
| ImageIO can't decode it | "Comment <n>'s screenshot can't be read as an image." |
| No size fits | "Comment <n>'s screenshot doesn't fit in 100,000 bytes, even at half its width." |

```swift
extension AgentCosts {
    /// The most bytes of the JPEG `read_screenshot` returns, under Claude's tool result cap of about 150,000 characters after base64.
    public static let mcpScreenshotBytes = 100_000
}

extension CLI {
    /// The JPEG of a review comment's screenshot, within `AgentCosts.mcpScreenshotBytes`; throws with the table's messages.
    static func screenshotJPEG(review: UUID, comment: Int, stateFile: URL, isAppRunning: Bool) throws(CLIError) -> Data
}

let jpeg = try CLI.screenshotJPEG(review: id, comment: number, stateFile: environment.stateFile, isAppRunning: environment.isAppRunning())
```

**The JPEG.** This is a decision:

1. Decode the PNG with ImageIO.
2. Encode it as a JPEG at quality 0.8, at its own size.
3. If that's over `mcpScreenshotBytes`, encode at 75% of its width, then 50%, with the height in proportion, until one fits.
4. If none fits, refuse.

## Verification

Write the tests first. `swift test --filter MCPServerTests`, `--filter MCPToolsTests`, `--filter WaitTests` and `--filter MCPScreenshotTests`; then `swift test`.

- **The client, in `MCPServerTests`:**
  - `claude-ai`: `tools/list` has neither wait tool nor `take_send`, `capabilities` has no channel, and the instructions name neither wait tool nor channels.
  - `claude-code`, and a client without `clientInfo`: the same list, capabilities and instructions as before this step, with `read_screenshot` added.
  - `read_screenshot` returns an `image` block whose `data` decodes to the tool's JPEG.
- **The repository rule, in `MCPToolsTests`,** on scratch repositories and a written state file:
  - a project folder in a repository reads only that repository's reviews;
  - a default folder outside any repository reads the most recent window's repository with unreplied comments, skipping a more recent window whose comments all have replies, which `all` picks;
  - the desktop client with a default folder inside a repository ignores it;
  - no window with comments gives `{"reviews":[],"version":1}`;
  - `repo` outside a repository is still an error;
  - Heres not running is still an error.
- **The wait, in `WaitTests`:** with `commonDir` nil, a Send from any window is taken and returned with its own repository's instructions. A Send that was pending at the start is skipped, as now.
- **`read_screenshot`, in `MCPScreenshotTests`,** with PNGs made by the test:
  - A plain 1,200 × 900 PNG returns a JPEG (it starts with `FF D8`) of at most 100,000 bytes, at full size.
  - A noisy 1,200 × 900 PNG comes back smaller, and still within the cap.
  - Each refusal in the table, with the file untouched: a path in another folder, a link in the folder pointing out, a name that isn't a UUID, a missing file, and a file that isn't an image.
- **The caps:** the existing size tests cover the reviews group with `read_screenshot`, and the instructions with and without `waits`.

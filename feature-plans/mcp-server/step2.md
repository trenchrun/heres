# Step 2 — Selection and reviews

## Goal

The server gains the tools that read what the user does in Heres:
- the selection, and waiting for a Send;
- reviews, and waiting for a Send Review;
- and replying to a review's comments.

A wait cancelled by the client takes nothing. A long wait reports progress, so that Claude Code doesn't end it. The selection is also a resource that a prompt can @-mention.

## Files affected

- `Sources/heres-cli/SendWait.swift`: `waitToTake` returns without taking once its task is cancelled.
- `Sources/heres-cli/RepliesInput.swift`: `decodeReplies` on a decoded object.
- `Sources/heres-cli/CLI.swift`:
  - `postReplies`' check, write and open move into a function `reply_to_review` shares.
  - `printSnapshot` becomes internal.
  - The repository's common dir comes from a `Repo` for a given folder.
- `Sources/heres-cli/MCPServer.swift`: progress tokens and `notifications/progress`; `resources/list`, `resources/read` and `resources/templates/list`; the resources capability.
- `Sources/heres-cli/MCPTools.swift`:
  - `MCPEnvironment.progressInterval` and `MCPCallContext.progress`;
  - the five tools;
  - the instructions' part for them.
- `Tests/CLITests/WaitTests.swift`, `Tests/CLITests/MCPServerTests.swift`, `Tests/CLITests/MCPToolsTests.swift`.
- `README.md`.

## Change surface

### Cancelled waits

`waitForSend`, `waitForReview` and `waitToTake` keep their signatures.

- Once the calling task is cancelled, `waitToTake` takes no further Send. It checks for cancellation before each take and stops waiting.
- It then returns nil, and the caller tells this apart from the timeout with `Task.isCancelled`.
- The CLI never cancels, so its behaviour doesn't change.

### Shared operations

```swift
extension CLI {
    /// Decodes `heres review reply`'s input object, as `decodeReplies(_: Data)` does after reading it.
    static func decodeReplies(_ object: [String: JSONValue]) throws(NotesInputError) -> RepliesInput
    /// Checks replies against the state file, writes them and hands the app their URL without activating; deletes the file when the handoff fails.
    static func sendReplies(_ input: RepliesInput, stateFile: URL, isAppRunning: Bool,
                            openInApp: (URL, Bool) async throws(CLIError) -> Void) async throws(CLIError)
}
```

- `postReplies` keeps reading stdin or a file and its exit codes. It calls `sendReplies` after decoding.
- The tools print through the CLI's functions from `agent-context`, into a string:
  - for the selection, `selectedWindows` and `SelectionSnapshot.json(within:)`;
  - for a Send, `printSnapshot`;
  - for reviews, `reviews(in:commonDir:comments:)` with `\.unrepliedComments` or `\.comments`, `reviewsJSON(_:within:quotingLines:)` and `takeReviewSends`.

  So their output is byte for byte the CLI's, without the trailing newline.
- Each call that prints reads the settings with `readSettings(besides: environment.stateFile)`, for `sizeLimit` and `quotedLines`. A read error is an `isError` result with the CLI's message.

### Progress

```swift
struct MCPEnvironment {
    /// How often a wait reports progress: 60 seconds, shorter in tests.
    let progressInterval: Duration
}

struct MCPCallContext {
    /// Sends `notifications/progress` when the request's `_meta.progressToken` was given; does nothing otherwise.
    let progress: @Sendable (_ progress: Double, _ total: Double?, _ message: String?) async -> Void
}
```

- The notification's params are `{progressToken, progress, total, message}`, with the token echoed as the client sent it.
- The server drops any progress for a request once it has written that request's response or the call has been cancelled.
- The waits report every `progressInterval`, with:
  - `progress`: the seconds waited;
  - `total`: the timeout;
  - `message`: "Waiting for the user to press Send in Heres" or "Waiting for the user to press Send Review in Heres".

### Tools

| Tool | Arguments | Does | Result text | Annotations |
|---|---|---|---|---|
| `read_selection` | `repo`, `all` (boolean, false by default) | checks Heres is running, resolves `repo`'s common dir (nil outside a work tree), then picks with `selectedWindows`, as `heres selection [--all]` does | `heres selection`'s JSON, within the size limit | `readOnlyHint` true, `openWorldHint` false |
| `wait_for_selection` | `timeout`: integer 1 to 3600, 600 by default | `waitForSend`, reporting progress | the Send as `heres selection --wait` prints it, within the size limit | `readOnlyHint` false, `destructiveHint` false, `openWorldHint` false |
| `read_reviews` | `repo`, `all` | checks Heres is running, then prints the reviews of the repository's common dir with their unreplied comments, or every comment with `all`, and takes the printed reviews' Sends, as `heres review [--all]` does | `heres review`'s JSON, within the size limit and with quoted lines as the settings say | `readOnlyHint` false, `destructiveHint` false, `openWorldHint` false |
| `wait_for_review` | `repo`, `timeout` | `waitForReview` on the repository's common dir, reporting progress | the Send Review as `heres review --wait` prints it | as `wait_for_selection` |
| `reply_to_review` | `review` (UUID string), `replies`: 1 to 100 `{comment, text, addressed}` | `decodeReplies`, then `sendReplies` | "Sent N replies to Heres." | `readOnlyHint` false, `destructiveHint` false, `idempotentHint` true, `openWorldHint` false |

**Outcomes:**
- **A timeout** is an `isError` result with the CLI's message: "No selection was sent within 600 seconds." or "No review was sent within 600 seconds."
- **"Heres isn't running."** and **"Heres quit."** are `isError` results.
- **A cancelled wait** is `.cancelled`, so no response is written.
- **`timeout` outside 1 to 3600,** or not a whole number, is `timeout: expected whole seconds from 1 to 3600`.

**Each description says:**
- for `read_selection`: when to call it (the user refers to "this commit", "these lines" or what they see in Heres). It gives the repository's most recently focused window, or another repository's when none of it is open, and `repo` says which. `all` lists every window, for a window the user names in another repository. Also the fields from the skill's `selection.md`:
  - `repo`, `commit`, `uncommitted`, `range`, `parent`, `file`, `note`, `lines` and `truncated`;
  - and reading more context with git in `repo`.
- for the waits: tell the user to press ⌘↩ (Edit ▸ Send Selection to Agent) or ⇧⌘↩ (Edit ▸ Send Review to Agent) first. They take only what is sent after the call starts, and a timeout means asking the user rather than waiting again.
- for the review tools: the comment fields from the skill's `reviews.md` (`number`, the place, `file`, `lines`, `diffLines`, `text`, `reply`). `diffLines` may be absent: to fit, or when the user turned quoted lines off. `read_reviews` lists the comments still without a reply, and `all` adds the replied ones. It takes the latest Send, so the Send doesn't arrive again with a prompt.
- for `reply_to_review`: reply to each comment as soon as it is done. `addressed` is true when the code changed as asked, and false with the answer in `text`. The text is a short paragraph in the notes' Markdown subset. "isn't open in Heres" means the user closed the review, so tell them.

**Instructions,** this step's part:
- When the user refers to what they're looking at in Heres, call `read_selection`. When they name another repository, pass it as `repo`, or call with `all`.
- When they will pick something or review in Heres, tell them which command to press, then call `wait_for_selection` or `wait_for_review`.
- **For a review,** fix what each comment asks and reply with `reply_to_review` as each is done.
  - Find working-tree lines by `diffLines`' text, since their numbers are as of the comment.
  - Don't commit work under review unless asked.

### The resource

| Request | Answer |
|---|---|
| `resources/list` | `{resources: [{uri: "heres://selection", name: "selection", title: "Selection in Heres", description, mimeType: "application/json"}]}` |
| `resources/read` `{uri: "heres://selection"}` | `{contents: [{uri, mimeType: "application/json", text: <read_selection's text without arguments>}]}` |
| `resources/read` of a failed selection | `-32603` with the message, such as "Heres isn't running." |
| `resources/read` of another URI | `-32002` "Resource not found", `data: {uri}` |
| `resources/read` without a string `uri` | `-32602` |
| `resources/templates/list` | `{resourceTemplates: []}` |

- The `initialize` result's capabilities gain `"resources": {}`, with no `subscribe` or `listChanged`.
- Like other requests, these get `-32600` before `initialize`.

### Docs

**`README.md`'s MCP server section gains:**
- the five tools;
- the resource, with `@heres:heres://selection` in Claude Code;
- and that Claude Code moves a wait to the background after 2 minutes.

## Verification

Tests first, following the `tdd` skill.

- **`swift test`:**
  - **`WaitTests`:**
    - a wait whose task is cancelled returns nil, and a Send written afterwards stays untaken (`takeSend` still returns true);
    - the same for `waitForReview`.
  - **`MCPToolsTests`,** on a temporary state folder, with `isAppRunning` stubbed:
    - **`read_selection`:**
      - the default folder's repository's window, as the CLI prints it;
      - every window with `all`;
      - another repository's when `repo` names it;
      - a 6,000 size limit from a settings file in the state folder trims lines;
      - a broken settings file is `isError` naming the key;
      - "Heres isn't running."
    - **`wait_for_selection`:** a Send written after the call starts is returned in the wait's format and taken; the 1-second timeout gives its message; a bad `timeout` is named.
    - **`read_reviews`:** on a `RepoBuilder` repo whose common dir the state file's windows name:
      - the repository's reviews are printed with their unreplied comments, and their Sends taken;
      - `all` adds the replied comments;
      - with `quotedLines` off, `diffLines` is left out;
      - another repository's reviews are left.
    - **`wait_for_review`:** a Send Review written after the call starts is returned.
    - **`reply_to_review`:** replies are written to `replies/` and their URL handed over without activating; an unknown review gives "isn't open in Heres"; `replies[0].text` is named.
  - **`MCPServerTests`:**
    - **Progress:** with a 50 ms interval and a `progressToken`, increasing progress notifications precede the wait's response; there are none without a token, and none after the response.
    - **Cancellation:** `notifications/cancelled` for a running `wait_for_selection` leaves no response, and a Send written afterwards stays untaken.
    - **The end of input:** a running wait gets no response, and its Send stays untaken.
    - **Resources:** each row of the resource table, and the resources capability.
  - The CLI's existing selection, review and reply tests pass unchanged.
- **Stdio smoke test,** as in step 1, with Heres not running: `read_selection` and `resources/read` of `heres://selection` answer "Heres isn't running.", as an `isError` result and as `-32603`.

**Launches,** each asked for first, after `scripts/build.sh debug`. Each runs in a Claude Code session started with step 1's `--mcp-config`, on a scratch repo open in Heres:
- **A Send:** ask the agent to wait for a selection. It calls `wait_for_selection`. After 2 minutes Claude Code moves the call to the background. Press ⌘↩, and the selection arrives as the task's result.
- **A review:** ask the agent to wait for a review, comment on two lines, and press ⇧⌘↩. The agent receives both comments and answers with `reply_to_review`. The cards show the replies, and Heres stays behind.
- **An interrupted wait:** press Esc while `wait_for_selection` waits, then run `heres selection --wait` in a terminal and press ⌘↩. The terminal receives the Send, which shows that Claude Code cancels the call and the wait took nothing. If it doesn't, record it in the step's report: the summary's risk of an abandoned wait then applies to Claude Code.
- **The resource:** a prompt with `@heres:heres://selection` carries the current selection of the session's repository.

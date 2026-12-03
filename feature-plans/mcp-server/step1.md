# Step 1 — The server and the place tools

## Goal

`heres mcp` serves MCP over stdio with the `initialize` handshake. It offers three tools that open Heres or cite it: `open`, `link` and `show_notes`. They take a note's place fields and check them as `heres notes` does.

## Files affected

- `Package.swift`: `CLITests` depends on `RepoBuilder` as well.
- `Sources/heres-cli/CLI.swift`: the `mcp` command (parsing, running, usage, help). `Repo` opens a given folder, and the app handoff becomes internal for the server's environment.
- `Sources/heres-cli/NotesInput.swift`: `PlaceInput` and `decodePlace`, which `decodeNote` uses, a resolver for places shared with `resolveNotes`, and `decodeNotes` on a decoded object.
- `Sources/heres-cli/MCPServer.swift` (new): framing, JSON-RPC dispatch, the lifecycle, the writer and `serve`.
- `Sources/heres-cli/MCPTools.swift` (new): `MCPEnvironment`, `MCPTool`, the instructions, and the `open`, `link` and `show_notes` tools.
- `Tests/CLITests/CLITests.swift`, `Tests/CLITests/MCPServerTests.swift` (new), `Tests/CLITests/MCPToolsTests.swift` (new).
- `README.md`, `CLAUDE.md`.

## Change surface

### The command

```swift
case mcp
```

- `heres mcp` takes no arguments. `-h`/`--help` prints the help, and anything else is the usage error "mcp takes no arguments". A folder named `mcp` opens as `./mcp`.
- `run` returns `MCPServer.serve(environment: .live(...))`'s exit code.
- **Usage line:** `heres mcp`.
- **Help paragraph:** it serves the agent commands as Model Context Protocol tools on stdin and stdout, for an MCP client to start, and the README shows how to add it.

### Places

```swift
/// What a note, `open` or a `link` target is on, as typed; a nil place is the repository itself.
struct PlaceInput: Equatable {
    let place: NotePlace?
    let file: RepoPath?
    let lines: LineRange?
}

extension CLI {
    /// Decodes a place's keys (commit, uncommitted, base, mergeBase, file, lines, side); mistakes are named by the fields' prefix.
    static func decodePlace(_ fields: InputFields) throws(NotesInputError) -> PlaceInput
    /// Decodes `heres notes`' input object, as `decodeNotes(_: Data)` does after reading it.
    static func decodeNotes(_ object: [String: JSONValue]) throws(NotesInputError) -> NotesInput
}
```

```swift
/// Resolves places' revisions in a repo, each distinct revision and range once, reporting merge-base choices through `warn`.
struct PlaceResolver {
    init(repoName: String, resolve: @escaping (String) async throws(CLIError) -> CommitHash?,
         mergeBases: @escaping (CommitHash, CommitHash) async throws(CLIError) -> [CommitHash], warn: @escaping (String) -> Void)
    /// The commit, uncommitted flag and base an `OpenTarget` or `NoteAnchor` takes for a place; nil place gives none of them.
    mutating func resolve(_ place: NotePlace?) async throws(CLIError) -> (commit: CommitHash?, uncommitted: Bool, base: CommitHash?)
}
```

- **`decodePlace`** applies `decodeNote`'s place rules and messages unchanged:
  - commit or uncommitted, not both;
  - `mergeBase` requires `base`;
  - `lines` requires `file`, and `side` requires `lines`.

  It adds two rules for a nil place: `file` requires commit or uncommitted, and so does `base`. Unknown keys stay the caller's check, since each caller takes other keys too.
- **`decodeNote`** builds its `NoteInput` from `decodePlace`, and still requires a place ("expected commit or uncommitted"). `NoteInput` keeps its fields, so `NotesInputTests` stay as they are.
- **`resolveNotes`** resolves through `PlaceResolver`, whose caches it held before. Its messages and warnings don't change.
- **`Repo`** gains an initializer from a folder URL. `Repo(".")` stays for the commands.

### `MCPEnvironment`

```swift
/// What the server's tools reach outside the process; tests replace it.
struct MCPEnvironment: Sendable {
    /// The folder tools use without `repo`.
    let defaultFolder: URL
    let stateFile: URL
    let isAppRunning: @Sendable () -> Bool
    let openInApp: @Sendable (_ url: URL, _ activates: Bool) async throws(CLIError) -> Void
    /// `serverInfo.version`.
    let version: String

    /// `CLAUDE_PROJECT_DIR` when set and not empty, else the working directory; the real state file, running check and handoff.
    static func live(environment: [String: String], currentDirectory: URL) -> MCPEnvironment
}
```

- **`version`** is `CFBundleShortVersionString` of the app the CLI belongs to, found as `findApp` finds its enclosing bundle, or `dev` when the binary isn't in an app bundle.
- **`repo`** is a string argument: an absolute folder, or one relative to `defaultFolder`. It opens through `Repo`, with the CLI's messages for a folder outside a work tree.

### The protocol

```swift
/// Splits a byte stream into messages at LF bytes only, dropping a CR before the LF and blank lines.
struct MCPFramer {
    mutating func append(_ byte: UInt8) -> FramedLine?
    /// The last line, when the input ends without a LF.
    mutating func finish() -> FramedLine?
}

enum FramedLine: Equatable {
    case message(Data)
    /// A line over 2 MiB, skipped up to its LF.
    case tooLong
}
```

```swift
/// One MCP client: answers requests in order of arrival and runs tool calls concurrently, writing each message as one line.
actor MCPServer {
    init(tools: [MCPTool], environment: MCPEnvironment, write: @escaping @Sendable (Data) async -> Void)
    func receive(_ line: FramedLine) async
    /// The end of input: cancels running calls, waits for them, then returns.
    func finish() async
    /// Reads stdin with `MCPFramer` and writes stdout until stdin ends; returns 0.
    static func serve(environment: MCPEnvironment) async -> Int32
}
```

Splitting on LF bytes only matters because `FileHandle.bytes.lines` also splits on U+2028, U+2029 and U+0085, and a JSON string may hold those raw.

**Messages.** Each output message is compact JSON with sorted keys and `"jsonrpc": "2.0"`, followed by one LF. Whole messages never interleave.

| Input | Answer |
|---|---|
| Not JSON, or a `tooLong` line | `-32700`, `id` null |
| A JSON array (a batch) | `-32600` "batches aren't supported", `id` null |
| An object without a string `method` and without `result` or `error` | `-32600`, `id` null |
| An `id` that isn't a string or an integer | `-32600`, `id` null |
| A response (`id` with `result` or `error`) | ignored: the server sends no requests |
| A notification other than the two below | ignored |
| `notifications/initialized` | ignored in this step; step 3 starts the watcher on it |
| `notifications/cancelled` `{requestId}` | the call is cancelled, and no response is written for it, even if it finishes |
| `server/discover`, at any time | `-32601`, so that dual-era clients fall back to `initialize` |
| `ping`, at any time | `{}` |
| `initialize` `{protocolVersion, …}` | the result below. A missing or non-string `protocolVersion` gets `-32602`. A second `initialize` gets `-32600` |
| Any other request before `initialize` | `-32600` "send initialize first" |
| `tools/list` | `{tools}`, in the order the server holds them, without `nextCursor` |
| `tools/call` `{name, arguments?}` | the tool's result. A missing `name`, an unknown tool, or `arguments` that aren't an object get `-32602`. A missing `arguments` is `{}` |
| Another method | `-32601` |

**The `initialize` result:**
- `protocolVersion`: the client's revision when it is `2025-11-25` or `2025-06-18`, else `2025-11-25`.
- `capabilities`: `{"tools": {}}`. Steps 2 and 3 add theirs.
- `serverInfo`: `{"name": "heres", "title": "Heres", "version": <environment.version>}`.
- `instructions`: the text below.

**The end of input:**
1. `serve` calls `finish`, which cancels every running call.
2. A call that ends on cancellation, the waits of step 2, gets no response. A call that finishes anyway gets its response.
3. Then the process exits 0.

### Tools

```swift
/// A tool as `tools/list` lists it, and what a call runs.
struct MCPTool: Sendable {
    let name: String
    let title: String
    let description: String
    /// A JSON Schema object with `"additionalProperties": false`.
    let inputSchema: JSONValue
    let annotations: [String: JSONValue]
    let call: @Sendable (_ arguments: [String: JSONValue], _ context: MCPCallContext) async -> MCPCallOutcome
}

/// What a running call reaches: the environment, and in step 2 progress.
struct MCPCallContext: Sendable {
    let environment: MCPEnvironment
}

enum MCPCallOutcome: Equatable {
    /// `{"content": [{"type": "text", "text": text}]}`, with `"isError": true` when it failed.
    case result(text: String, isError: Bool)
    /// Ended on cancellation: no response.
    case cancelled
}
```

- **The server checks every argument itself,** whatever the schema says. Unknown keys are rejected as `heres notes` rejects them.
- **Failures** are `isError` results whose text is the message:
  - the CLI's `CLIError` message, without its `heres:` prefix;
  - or the `NotesInputError` message, which names the argument, such as `notes[2].lines: requires file`.
- **Warnings,** such as several merge bases, follow a result's text on their own lines, as `warning: …`.

**The place schema,** shared by the three tools:

| Key | Type | Meaning |
|---|---|---|
| `commit` | string | a revision, compared with its first parent, or a range's head with `base` |
| `uncommitted` | `true` | the uncommitted changes against HEAD, or the working tree against `base` |
| `base` | string | makes the place a range, as `heres diff <base> [<commit>]` compares |
| `mergeBase` | `true` | compares with the merge base, as `--merge-base` does; needs `base` |
| `file` | string | a path relative to the repository's top level, as git prints it |
| `lines` | string | `<n>[-<m>]` |
| `side` | `"old"` or `"new"` | numbers `lines` as `--side` does |

**The tools:**

| Tool | Arguments | Does | Result text | Annotations |
|---|---|---|---|---|
| `open` | `repo`, the place keys, `background` (boolean) | builds the `OpenTarget` from the resolved place and hands its URL to `openInApp`, activating unless `background` | "Opened in Heres." | `readOnlyHint` false, `destructiveHint` false, `idempotentHint` true, `openWorldHint` false |
| `link` | `repo`, `targets`: 1 to 100 objects of the place keys without `uncommitted` | builds each target's URL without opening anything | the URLs, one per line, in order | `readOnlyHint` true, `openWorldHint` false |
| `show_notes` | `repo`, `background`, `title`, `notes` (each a place with `text`) | decodes `title` and `notes` with `decodeNotes(_: [String: JSONValue])`, resolves, writes and opens them as `postNotes` does, discarding the set when the open fails | "Sent N notes to Heres." | `readOnlyHint` false, `destructiveHint` false, `idempotentHint` true, `openWorldHint` false |

- `link` refuses a target with `uncommitted` as `targets[i]: uncommitted changes get no links, since their lines move`. It also refuses a count outside 1 to 100.
- The same target gives the same URL as `heres link` or `heres link diff`.
- `postNotes`' write and open move into a function that both it and `show_notes` call. The CLI's exit codes don't change.
- **Each description says:**
  - when to call the tool: `link` unprompted when pointing the user at history, `open` and `show_notes` only when the user asks;
  - the place keys, by reference to the schema's descriptions;
  - and for `show_notes`, the skill's "Writing notes" rules: one point per note, pinned to lines the diff shows, notes staying at their line numbers, the limits, and the Markdown subset without links.

**Instructions,** this step's part:
- Heres is a Git history viewer on macOS.
- Cite commits, files and lines as Markdown links built with `link` whenever pointing the user at them. Uncommitted lines get no links: cite them as plain text, such as `src/app.js:40-58`.
- Call `open` or `show_notes` only when the user asks to see something, or to be walked through changes, in Heres. Never call them unprompted, even in the background: they replace what the window shows.

### Docs

- **`README.md`** gains an MCP server section after Prompt hook:
  - adding it to Claude Code with `claude mcp add --scope user heres -- heres mcp`, with the full path when `heres` isn't on Claude Code's PATH;
  - other clients' stdio configs run `heres mcp`;
  - the default repository;
  - and the three tools.
- **`CLAUDE.md`:**
  - **Commands:** after the `heres hook` line, add "Serve the agent commands to MCP clients as tools over stdio: `heres mcp`, added to Claude Code with `claude mcp add --scope user heres -- heres mcp`".
  - **Architecture:** the `Sources/heres-cli` bullet ends with "; and `heres mcp` serves the same commands as Model Context Protocol tools over stdio".

## Verification

Tests first, following the `tdd` skill.

- **`swift test`:**
  - **`MCPServerTests`,** on an `MCPServer` with stub tools (one that returns at once, one that waits until cancelled) and a collected output:
    - **framing:** LF-only splitting, a raw U+2028 inside a string kept, CRLF, blank lines, a final line without LF, a line over 2 MiB answered `-32700` with the next line still read;
    - **each row of the messages table;**
    - **`initialize`:** `2025-06-18` echoed, `2026-07-28` and `2024-11-05` answered `2025-11-25`, `serverInfo` and the tools capability;
    - **`tools/list`:** the tools in order, each schema an object;
    - **concurrency:** a waiting call doesn't hold up a later call's response;
    - **cancellation:** `notifications/cancelled` leaves no response;
    - **the end of input:** the waiting call gets no response, a call that finishes gets one, and `finish` returns.
  - **`MCPToolsTests`,** on temporary repos built with `RepoBuilder`, a stub `openInApp` recording URLs and activation, and a temporary state folder:
    - **`open`:**
      - a commit with file and lines;
      - `{}`, the repository;
      - `uncommitted`;
      - a range with `mergeBase`;
      - `background` not activating;
      - `repo` relative to the default folder, and the default folder used without it;
      - a revision naming no commit, with the CLI's message;
      - place mistakes named, and an unknown key.
    - **`link`:** URLs in order equal to the `OpenTarget` URLs of the same targets, nothing handed to the app, `uncommitted` refused with its index, and 0 or 101 targets refused.
    - **`show_notes`:** the set written beside the state file and its `notes=` URL handed over; the set deleted when the handoff fails; `notes[0].text` named.
    - **`MCPEnvironment.live`:** `CLAUDE_PROJECT_DIR` used, an empty one ignored, and the working directory otherwise.
  - **`CLITests`:** `mcp`, `mcp --help`, `mcp extra`, and the help naming `heres mcp`.
- **Stdio smoke test:** pipe these lines into `swift run heres-cli mcp` from this repo, then check with `node -e` that every output line parses as JSON-RPC 2.0.
  - **Input:**
    - `server/discover` (id 0);
    - `initialize` with `protocolVersion` `2025-11-25` (id 1);
    - `notifications/initialized`;
    - `tools/list` (id 2);
    - `tools/call` `link` with targets `{"commit": "HEAD"}` and `{"base": "HEAD~2", "commit": "HEAD", "file": "README.md"}` (id 3).
  - **Expected output:**
    - id 0 is `-32601`;
    - id 1 carries `2025-11-25`;
    - id 2 lists three tools;
    - id 3's text holds two `heres://open` URLs;
    - nothing else is written;
    - and the process exits 0 once stdin ends.

**Launches,** each asked for first, after `scripts/build.sh debug`:
- **Through the pipe:** send `open` with a commit, file and lines, then `show_notes` with `background`, into `build/Heres.app/Contents/Helpers/heres mcp`, on a scratch repo. Heres opens on the lines, then shows the notes without coming forward.
- **In Claude Code:** the user runs `claude --mcp-config '{"mcpServers":{"heres":{"command":"<absolute path>/build/Heres.app/Contents/Helpers/heres","args":["mcp"]}}}'` in a scratch repo.
  - `/mcp` lists `heres` as connected, with three tools.
  - Asked about HEAD, the agent cites it with a `link` URL.
  - Asked to show a file's diff in Heres, it calls `open`.

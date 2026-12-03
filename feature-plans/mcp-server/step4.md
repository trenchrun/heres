# Step 4 — The server follows the settings

## Goal

The user can turn off push and each group of the server's tools in Heres' Settings, which state what each costs in a session's context. At `initialize`, the server lists only the tools, the resource, the capability and the instructions' parts that the settings leave on. Its links sentence follows the `links` setting.

## Files affected

- `Sources/GitCore/AgentSettings.swift`: the keys `mcpPush`, `mcpPlaceTools`, `mcpSelectionTools` and `mcpReviewTools`, and `AgentCosts`' MCP caps.
- `Sources/GitCore/SettingsRequest.swift`: `setSettings` takes the four keys, and `replyData`'s costs gain the caps.
- `Tests/GitCoreTests/AgentSettingsTests.swift`, `Tests/GitCoreTests/SettingsRequestTests.swift`.
- `Sources/heres-cli/MCPTools.swift`: each tool's group, and the instructions built from the listed groups' parts and the `links` setting.
- `Sources/heres-cli/MCPServer.swift`: reads the settings at `initialize`, and lists, advertises and serves by them.
- `Tests/CLITests/MCPToolsTests.swift`, `Tests/CLITests/MCPServerTests.swift`.
- `web/js/settings-model.js`: the MCP server section's rows.
- `web/js/settings-view.js`: section headings.
- `web/test/settings-model.test.js`.
- `web/test/fixtures/settings.json`: regenerated with `swift run make-fixtures`.
- `README.md`: the MCP server section and the Settings section.

## Change surface

### Settings

Four booleans, each `true` by default, are read and written as `agent-context`'s keys are:

| Key | Group | Tools and parts |
|---|---|---|
| `mcpPlaceTools` | places | `open`, `link`, `show_notes`; step 1's instructions part, apart from the opening sentence |
| `mcpSelectionTools` | selection | `read_selection`, `wait_for_selection`, the `heres://selection` resource; step 2's selection sentences |
| `mcpReviewTools` | reviews | `read_reviews`, `wait_for_review`, `reply_to_review`; step 2's review sentences |
| `mcpPush` | push | the `claude/channel` capability, the watcher, `take_send`; step 3's part |

```swift
public static let mcpInstructions = 2_000
public static let mcpToolGroup = 4_000
public static let mcpNotice = 400
```

- **`mcpInstructions`:** the most characters of instructions, with every group on.
- **`mcpToolGroup`:** the most characters of each group's tool definitions, as `tools/list` encodes them.
- **`mcpNotice`:** the most characters of a notice's `content`, for a repo path of 100 characters.

`replyData`'s `costs` gains `mcpInstructions`, `mcpToolGroup` and `mcpNotice`.

### The server

```swift
/// A tool's settings group.
enum MCPToolGroup: String, CaseIterable, Sendable { case places, selection, reviews, push }

extension MCPTool {
    /// The group whose switch lists the tool.
    var group: MCPToolGroup { get }
}

extension CLI {
    /// The instructions for the groups listed, with links unprompted or only on request.
    static func mcpInstructions(groups: Set<MCPToolGroup>, links: Bool) -> String
}

let text = CLI.mcpInstructions(groups: [.places, .reviews], links: settings.links)
```

- **At `initialize`,** the server reads the settings once with `AgentSettings.read`. A missing file means the defaults. An unreadable one also means the defaults, and logs "heres mcp: <message>; using the default settings" to stderr.
- **What the settings decide:**
  - **`tools/list`:** the tools of the groups that are on, in the server's order.
  - **The capabilities:**
    - `resources` only with the selection group;
    - `experimental["claude/channel"]` only with push.
  - **The watcher:** starts only with push.
  - **`tools/call`:** a tool of a group that is off gets `-32602` "unknown tool", as a name the server doesn't know does.
  - **The resource requests:** with the selection group off, they get `-32601`.
- **The instructions:**
  - The opening sentence on what Heres is.
  - Then the parts of the listed groups, in step order.
  - With `links` on, the places part says to cite links built with `link` whenever pointing the user at history. With it off, it says to cite them when the user asks for Heres.
- **When they apply:** the switches and `links` hold for the session's life. Each call still reads `sizeLimit` and `quotedLines`, as step 2 does.

### The Settings page

- A section headed "MCP server (`heres mcp`)" follows the four rows, with a toggle for each key.
- The rows carry a `section` field, and the view shows a heading where it changes.

| Row | Says | Cost | Off |
|---|---|---|---|
| Push notices (`mcpPush`) | Claude Code sessions loaded with `heres mcp` as a channel hear of each Send from a window of their worktree | the `take_send` tool in each session that loads the server, and up to `tokens(mcpNotice)` per notice | No notices. Sends reach the hook, the waits and the read tools. Applies to new sessions |
| Place tools (`mcpPlaceTools`) | `open`, `link` and `show_notes` | up to `tokens(mcpToolGroup)` in each session that loads the server, less when the client defers tool definitions | Not listed. Agents use the `heres` commands. Applies to new sessions |
| Selection tools (`mcpSelectionTools`) | `read_selection`, `wait_for_selection` and the selection resource | as above | as above |
| Review tools (`mcpReviewTools`) | `read_reviews`, `wait_for_review` and `reply_to_review` | as above | as above |

The footer adds the server's instructions: up to `tokens(mcpInstructions)` in each session that loads it.

## Verification

- **`swift test --filter AgentSettingsTests`:** the four keys default to `true`, read and write, and reject a non-boolean naming the key.
- **`swift test --filter SettingsRequestTests`:** `setSettings` takes each key, and `replyData`'s costs carry the three caps.
- **`swift test --filter MCPToolsTests`:**
  - The instructions with every group on stay within `mcpInstructions`, and each group's definitions within `mcpToolGroup`.
  - A notice for a 100-character repo path is within `mcpNotice`.
  - `mcpInstructions(groups:links:)` leaves out each off group's part, and words links by `links`.
- **`swift test --filter MCPServerTests`,** with a settings file in the test's state folder:
  - Each switch off removes its tools from `tools/list`, and their calls get `-32602`.
  - With the selection group off, there is no `resources` capability and `resources/read` gets `-32601`.
  - With push off, there is no channel capability, and a Send written after `notifications/initialized` gives no notice.
  - An unreadable file gives the default tools and one stderr line.
  - A change to the file after `initialize` doesn't change `tools/list`.
- **The suites:** `swift test` and `node --test 'web/test/**/*.test.js'`, with `settings-model.test.js` covering:
  - the MCP rows, in their section, after the four;
  - their costs from the reply;
  - a reply without the MCP keys rejected, naming the first.
- **`swift run make-fixtures`** regenerates `settings.json` with the new keys and costs.
- **Mock mode:** `settings.html?mock` shows the MCP section, and its toggles persist across a reload.
- **Launch, asked first:** turn Review tools off in Heres' Settings, then start a Claude Code session with the server. Its tools list holds no review tool, and the other groups' tools are listed.

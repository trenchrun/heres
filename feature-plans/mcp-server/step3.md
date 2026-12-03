# Step 3 — Push

## Goal

A Claude Code session that loads `heres mcp` as a channel hears of each Send and Send Review from a window of its worktree when the user presses it. It then calls `take_send` to take and read it. A session that didn't load the channel drops the notice. The Send then waits, as before, for the hook, a wait or `read_reviews`. The skill and the docs describe the MCP route.

## Files affected

- `Sources/heres-cli/MCPChannel.swift` (new): `ChannelNotice`, `channelNotices` and the watcher.
- `Sources/heres-cli/MCPServer.swift`: the `claude/channel` capability. The watcher starts on `notifications/initialized` and stops at the end of input, and the server writes its notices.
- `Sources/heres-cli/MCPTools.swift`: the `take_send` tool, and the instructions' channel part.
- `Tests/CLITests/MCPChannelTests.swift` (new), `Tests/CLITests/MCPServerTests.swift`, `Tests/CLITests/MCPToolsTests.swift`.
- `skills/heres/mcp.md` (new), `skills/heres/SKILL.md`, `skills/heres-links/SKILL.md`, `README.md`, `CLAUDE.md`.

## Change surface

### Notices

```swift
/// A channel notice for one Send or Send Review.
struct ChannelNotice: Equatable {
    enum Kind: String { case selection, review }
    let kind: Kind
    let id: UUID
    /// The sending window's repo top level.
    let repo: String
    /// The Send Review's number of comments; nil for a selection.
    let comments: Int?
    /// `notifications/claude/channel`'s params: `content`, and `meta` with `kind`, `id` and `repo`.
    var params: JSONValue { get }
}

extension CLI {
    /// The Sends and Send Reviews of the windows of the worktree at `root` made since `since`, neither known nor delivered; adds their ids to `known`.
    static func channelNotices(
        in snapshot: SelectionSnapshot, root: String, since: Date, known: inout Set<UUID>, isDelivered: (UUID) -> Bool
    ) -> [ChannelNotice]
}
```

- **Matching:** a window matches when the `RepoKey` of its `repo` equals the server's top level's, so only the server's worktree counts. A window of another worktree of the same repository doesn't match. Its Send stays for the hook and the waits, which take it in any worktree.
- **Order:** the snapshot's windows in order, and within a window its selection Send before its Send Review.
- **Time:** comparing `at` with `since` leaves out Sends made before the server started. That includes a crashed app's file read in the moment before a relaunched Heres resets it.
- **`content`:**
  - **A selection:** "The user sent a selection from Heres, from the window of `<repo>`. Call the take_send tool with id `<id>` to read it, and use it as the selection they mean."
  - **A review:** "The user sent a review with N comments from Heres, from the window of `<repo>`. Call the take_send tool with id `<id>` to read it, then fix what each comment asks and reply to each with reply_to_review."
  - The skill and the instructions explain the rest.
- **`meta`:** `{"kind": "selection" | "review", "id": "<UUID>", "repo": "<path>"}`. Its keys contain only letters, which Claude Code requires, and its values are strings.

### The watcher

```swift
extension CLI {
    /// Writes a notice for each new Send of the worktree at `root` until cancelled; logs unreadable state files through `log`.
    static func watchSends(
        environment: MCPEnvironment, root: String, notify: @escaping @Sendable (ChannelNotice) async -> Void,
        log: @escaping @Sendable (String) -> Void, pollInterval: Duration = .seconds(2)
    ) async
}
```

1. It records the start time as `since`, and starts with `known` empty.
2. It checks for new Sends:
   - on each change the folder's dispatch source reports, while the state folder exists, as the wait watches it;
   - and on every `pollInterval`, which also covers a folder that appears later.
3. Each check does nothing while Heres isn't running, since a crash leaves the file behind. Otherwise it reads the snapshot with `readSnapshot`, and notifies `channelNotices`' result, in order.
   - `isDelivered` is whether the delivered marker exists.
4. An unreadable state file is logged once for each distinct message, and the watch goes on.

**In the server:**
- **The capability:** the `initialize` result's capabilities gain `"experimental": {"claude/channel": {}}`. It is always declared, since a client that doesn't load the server as a channel ignores it.
- **Starting:** on the first `notifications/initialized`, the server resolves the top level of `environment.defaultFolder` through `Repo` and starts `watchSends` in a task.
  - When the folder isn't in a work tree, it logs one stderr line, "heres mcp: <folder> isn't in a Git repository, so Sends aren't pushed", and doesn't watch.
- **Writing:** each notice is written as the notification `{"jsonrpc": "2.0", "method": "notifications/claude/channel", "params": <notice.params>}`.
- **Stopping:** `finish` cancels the watcher with the running calls.
- **Logs:** go to stderr, prefixed `heres mcp: `.

### `take_send`

| Arguments | Does | Result text | Annotations |
|---|---|---|---|
| `id`: a UUID string, in either case | finds the window whose `sent.id` or `review.sent.id` is `id`, and takes it with `takeSend` | the Send as `heres selection --wait` prints it, or the Send Review with the comments it carried as `heres review --wait` prints it | `readOnlyHint` false, `destructiveHint` false, `openWorldHint` false |

**Outcomes:**
- **Heres isn't running:** an `isError` result, "Heres isn't running."
- **No window holds that Send:** an `isError` result, "The Send <id> isn't in Heres any more: its window sent again or closed, or Heres quit."
- **Already taken:** not an error. "Another session, a wait or a prompt already took this Send; there is nothing to do."
- **Taken by this call:** the printed Send. It may come from any repository, since the id names it.

**The description says:** call it with the id a Heres channel notice gives, as soon as the notice arrives, then act on the Send as if it came with the user's prompt.

**Instructions,** this step's part:
- In Claude Code, Heres can push a notice into the session when the user presses Send or Send Review. The notice arrives as a `<channel>` message from this server.
- Call `take_send` with its id first. If it says the Send was taken, do nothing more. Otherwise act on it: a selection as the one the user means, a review by fixing and replying.

### Skill and docs

- **The skills,** within `agent-context`'s caps:
  - `skills/heres/SKILL.md`'s table of when to use each command gains a row: Heres' MCP tools are connected, or a channel notice from Heres arrives, so read `mcp.md`.
  - `skills/heres-links/SKILL.md` gains a line: when the Heres MCP tools are connected, the `link` tool builds the same URLs.
- **`mcp.md`** (new) says:
  - When the Heres MCP tools are connected, use them in place of the commands:
    - `link` for `heres link`;
    - `open` for `heres` and `heres diff`, with a note's place fields;
    - `show_notes`, `read_selection`, `wait_for_selection`, `read_reviews`, `wait_for_review` and `reply_to_review`.
  - Their arguments mean what the commands' do, except that `file` is relative to the repo's top level.
  - **A channel notice from Heres** names a Send. Call `take_send` with its id, then handle it as a Send that came with the prompt. When it says the Send was taken, do nothing.
  - Errors are tool results with the commands' messages.
- **`README.md`'s MCP server section gains Push:**
  - launching with `claude --dangerously-load-development-channels server:heres`. It is a research preview, for interactive sessions only, in Claude Code 2.1.80 or later. Team and Enterprise organizations need an admin to turn channels on.
  - Each session in the worktree of the window that sent gets a notice, and the first to take the Send gets it.
  - Without the flag, Sends reach the hook and the waits as before.
- **`CLAUDE.md`:**
  - **Commands:** the `heres mcp` line adds ", which also tells Claude Code sessions loaded with it as a channel of each Send".
  - **Architecture:** the `Sources/heres-cli` bullet's last clause becomes "and `heres mcp` serves the same commands as Model Context Protocol tools over stdio, and notifies Claude Code channel sessions of each Send".

## Verification

Tests first, following the `tdd` skill.

- **`swift test`:**
  - **`MCPChannelTests`:**
    - **`channelNotices`:**
      - a Send and a Send Review of a window of the server's worktree, matched through a symlinked path too;
      - none from another worktree of the same repository, or from another repository;
      - none before `since`;
      - each once through `known`;
      - none once delivered;
      - the order;
      - `params`' `content` naming `take_send` and the id, with `meta`'s keys and string values.
    - **`watchSends`,** on a temporary state folder with a 50 ms poll:
      - a Send written after it starts gives one notice;
      - none while Heres isn't running;
      - an unreadable file is logged once, and the watch goes on.
  - **`MCPServerTests`,** with the default folder a `RepoBuilder` repo:
    - the channel capability;
    - no notice before `notifications/initialized`;
    - a Send written after it gives one `notifications/claude/channel` line;
    - none after the end of input;
    - a default folder outside a repo writes no notices.
  - **`MCPToolsTests`:** the whole instructions stay under 2,000 characters, half Claude Code's cap.
  - **`SkillTests`** pass with `mcp.md` named by the core and within its cap.
  - **`MCPToolsTests` for `take_send`:**
    - a selection taken and printed;
    - a Send Review with only the comments it carried;
    - a second call answered "already took" without `isError`;
    - an unknown id, and Heres not running, as `isError`.

**Launches,** each asked for first, after `scripts/build.sh debug`, on a scratch repo open in Heres. The server is given by step 1's `--mcp-config`. If `server:heres` doesn't match a server given that way, put the server in the scratch repo's `.mcp.json` instead, and note which one worked in the README.
- **A channel session:** the user starts `claude --dangerously-load-development-channels server:heres` with the server.
  - While the session is idle, pressing ⌘↩ shows `← heres: …`, and the agent calls `take_send` and answers about the selection.
  - A Send Review is taken, fixed and replied to.
- **Without the flag,** with the README's prompt hook set up: ⌘↩ pushes nothing, and the next prompt carries the Send through the hook.
- **Channel sessions in two worktrees** of the scratch repo: ⌘↩ in one worktree's window notifies only that worktree's session.
- **Two channel sessions in one worktree:** after ⌘↩, both are notified. One takes the Send, and the other reports it was taken.

Finally, review the skill and the instructions against the built tools.

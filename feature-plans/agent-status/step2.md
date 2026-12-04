# Step 2 — Routing Sends to the session in their worktree

## Goal

A Send or Send Review goes to the Claude Code session working in the worktree it was sent from. It goes to the repository's other sessions only when no live session works in that worktree. The prompt hook and `heres mcp`'s push both follow this rule, and push follows a session that moved into another worktree. The waits and `heres review` are unchanged.

## Files affected

- `Sources/heres-cli/Hook.swift`: the delivery skips Sends from another worktree that has a live session.
- `Sources/heres-cli/CLI.swift`: the hook's help wording.
- `Sources/heres-cli/MCPChannel.swift`: `ChannelRouting` and the notices' filter, and the watcher building the routing at each check.
- `Sources/heres-cli/MCPServer.swift`: resolves the server's common dir with its root when the watch starts.
- `Sources/heres-cli/MCPTools.swift`: `MCPEnvironment` gains the server's process and the running check.
- `Tests/CLITests/HookTests.swift`, `Tests/CLITests/MCPChannelTests.swift`.
- `skills/heres/mcp.md`: which Sends a session hears of.
- `web/js/settings-model.js`: the Push notices row's description.
- `README.md`: Claude Code hooks, the MCP server's push, and the Push notices row.
- `CLAUDE.md`: the hook's command line.

## Change surface

### The rule

A session works in a worktree when its live record (step 1's `isLive`, with `ProcessLookup.isRunning`) names that worktree. Worktrees are compared as `RepoKey(root:)`. For a Send from a page of worktree P, in repository R:

1. A session working in P takes it.
2. When no live session works in P, any session of R takes it, the first to ask.
3. With Agent status off, each side routes as it does today, since Heres can't tell where sessions work. The hook takes Sends from any worktree of R. Push notifies only the servers whose project folder is in P.

### The hook

```swift
extension CLI {
    /// Whether a session working in `own` (nil without a record) takes a Send from a page of `page`, given the worktrees live sessions work in.
    static func takesSend(fromPage page: String, own: String?, liveWorktrees: Set<RepoKey>) -> Bool
}

let take = takesSend(fromPage: window.repo, own: record?.worktree, liveWorktrees: live)
```

- `hookOutput` gains `isRunning: (SessionProcess) -> Bool`, `ProcessLookup.isRunning` by default.
- The live worktrees come from `AgentSession.readAll`: live records of the session's repository (same common dir). Unreadable records are ignored.
- They're read only when a pending Send exists, so a prompt without one reads nothing more than in step 1.
- `own` is the record step 1 just wrote. It's nil with Agent status off, which keeps today's behavior.

### Push

```swift
/// Which Sends a server is notified of: those of its session's worktree, and those of its repository's worktrees without a live session.
struct ChannelRouting: Equatable {
    /// The worktree the server's session works in, else the server's root.
    let worktree: String
    let commonDir: String
    /// The worktrees live sessions work in; nil while Agent status is off, which notifies of `worktree`'s Sends only.
    let liveWorktrees: Set<RepoKey>?
}

extension CLI {
    static func channelNotices(
        in snapshot: SelectionSnapshot, routing: ChannelRouting, since: Date, known: inout Set<UUID>, isDelivered: (UUID) -> Bool
    ) -> [ChannelNotice]
}
```

- **`MCPEnvironment`** gains:
  - `sessionProcess: SessionProcess?`: `ProcessLookup.sessionProcess()` in `live`, nil by default;
  - `isRunning: @Sendable (SessionProcess) -> Bool`: `ProcessLookup.isRunning` by default.
- **`watchSends`** takes the server's `commonDir` beside `root`. At each check:
  1. It reads the settings.
  2. With `agentStatus` on, it reads the records and keeps the live ones.
  3. The server's own record is the live record whose `process` equals `sessionProcess`, the latest `at` first. `worktree` is that record's worktree, else `root`.
  4. `liveWorktrees` are the live records' worktrees in the server's repository.
  5. With Agent status off, or an unreadable settings file, `liveWorktrees` is nil and `worktree` is `root`, as today. An unreadable settings file is logged once, as unreadable state files are.
- **A notice** goes out for a window whose `repo` is `worktree`. It also goes out for one whose common dir is `commonDir` and whose `repo` isn't in a non-nil `liveWorktrees`. The notice's content and `meta` are unchanged.
- **`take_send`, the waits and `read_reviews`** are unchanged.

### Wording

| Where | Says |
|---|---|
| The hook's help, `CLAUDE.md`'s hook line, README's Claude Code hooks | A Send reaches the next prompt in the session working in the worktree it was sent from. When no session works there, it reaches any session of the repository |
| README's MCP server push paragraph, `mcp.md` | Sessions hear of each Send from the worktree they work in, and of Sends from the repository's worktrees where no session works |
| Push notices row (`settings-model.js`, README's Settings) | "Sessions that load the server as a channel hear of each Send from their worktree, or from a worktree no session works in." |

`mcp.md` stays within `AgentCosts.skillReference`.

## Verification

- **`swift test --filter HookTests`,** with records in the temporary sessions folder and a stub `isRunning`:
  - A Send from the session's own worktree is taken.
  - A Send from another worktree with a live session is left. The other session's hook then takes it.
  - A Send from a worktree without a session, or whose session's process stopped, is taken.
  - With Agent status off, Sends from every worktree are taken, as before.
  - A prompt without pending Sends reads no records.
- **`swift test --filter MCPChannelTests`:**
  - `channelNotices` with each routing: own worktree; another worktree with and without a live session; another repository; `liveWorktrees` empty and nil.
  - `takesSend` on the same cases.
  - `watchSends` on a temporary state folder:
    - a record whose process is the environment's moves the server to the record's worktree;
    - with no matching record, it uses `root`;
    - with Agent status off in the settings file, it notifies of `root`'s Sends only.
- **`swift test --filter SkillTests`:** the caps hold.
- **The suites:** `swift test` and `node --test 'web/test/**/*.test.js'`.
- **Launch, asked first:** a scratch repo with a linked worktree, both with the README's hook entries, and Heres open on it.
  1. Start an interactive Claude Code session in each worktree.
  2. Send from the linked worktree's page, then prompt in the main worktree's session first: the Send waits, and reaches the linked worktree's session on its next prompt.
  3. Quit the linked session, then Send from its page: the main session's next prompt gets it.
  4. Repeat 2 with both sessions started with `--dangerously-load-development-channels server:heres`: only the linked session is notified.

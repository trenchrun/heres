# Step 4 — Statuses in the app, and the Dock badge

## Goal

Heres reads the session records step 1's hook writes, keeps the live ones, and deletes the records of gone sessions. It serves each page its repository's statuses through step 3's `agentStatus` request and event. It sets the Dock badge when that setting is on, and applies the Agent status switches as they change in Settings.

## Files affected

- `Sources/GitCore/BridgeRequest.swift`: the `agentStatus` kind.
- `Tests/GitCoreTests/BridgeRequestTests.swift`.
- `Sources/Heres/AgentStatusStore.swift` (new): watching, liveness, cleanup, per-repository replies and the needs-you count.
- `Sources/Heres/Bridge.swift`: answers `agentStatus` from the store. The `agentStatus` event.
- `Sources/Heres/WorktreePage.swift`: passes the store to its bridge.
- `Sources/Heres/RepoWindowController.swift`: passes the store to its pages, and sends `agentStatus` to them when its repository's sessions change.
- `Sources/Heres/AppDelegate.swift`: owns and starts the store, routes its changes to windows, and sets the Dock badge.
- `Sources/Heres/SettingsBridge.swift`: applies `agentStatus`, `taskDescriptions` and `dockBadge` changes and resets.
- `Tests/AppTests/AgentStatusStoreTests.swift` (new), `Tests/AppTests/SettingsBridgeTests.swift`.
- `README.md`: an Agent status section, and the Settings section's rows.
- `CLAUDE.md`: the Heres architecture line.

## Change surface

### The request

`BridgeRequest` gains `case agentStatus`, decoded from the kind `agentStatus` without params, as `takeReplies` is.

### The store

```swift
/// Keeps the live Claude Code sessions from the sessions folder, deletes gone and unreadable records, and reports changes by repository.
@MainActor
final class AgentStatusStore {
    init(
        folder: URL, settingsFile: URL, isRunning: @escaping (SessionProcess) -> Bool = ProcessLookup.isRunning,
        now: @escaping () -> Date = Date.init
    )
    /// Called with the common dirs, as repo keys, whose sessions changed, and once with every key the settings affect.
    var onChange: (@MainActor (Set<RepoKey>) -> Void)?
    /// Live sessions that need you, in every repository; 0 while Agent status is off.
    private(set) var needsYouCount: Int
    /// Watches the folder and checks the processes every 5 seconds.
    func start()
    /// Reads the settings and the folder again now.
    func refresh()
    /// The `agentStatus` reply for the repository with `commonDir`.
    func replyData(commonDir: String) -> [String: JSONValue]
}

let reply = BridgeReply.success(agentStatus.replyData(commonDir: client.repo.commonDir))
```

- **Reading:**
  - `refresh` reads the settings and `AgentSession.readAll`, and keeps the records `isLive` keeps.
  - It deletes gone records and unreadable ones, logging each unreadable file once with its reason.
  - It runs at `start`, on each change in the folder, every 5 seconds for the process checks, and when Settings change.
  - The app creates the folder at `start` so that it can watch it.
- **With Agent status off,** it keeps no sessions and watches nothing. Its replies are empty and the count is 0.
- **Changes:** after each refresh, `onChange` gets the common dirs whose live sessions differ from the last refresh, if any.
- **`replyData`:**
  - `{"sessions": [...]}` in step 3's shape.
  - The live sessions whose common dir matches the repository's, compared as `RepoKey`.
  - `since` and `at` as ISO 8601 UTC.
  - `task` is null for a prompt task while `taskDescriptions` is off.
- **An unreadable settings file** counts as Agent status off, and the store logs it once. Settings already shows the error.

### Pages and windows

- `Bridge` answers `.agentStatus` with `replyData` for its client's common dir. `Event.agentStatus` sends `{"type": "agentStatus"}`.
- Each `RepoWindowController` sends `agentStatus` to every page, shown or hidden, when `onChange` names its key. `AppDelegate` routes `onChange` to its windows by key.

### The Dock badge

After each change, `NSApp.dockTile.badgeLabel` is the needs-you count as text when `dockBadge` is on and the count is above 0, and nil otherwise.

### Settings

`SettingsBridge` gains the store and calls `refresh` after a write or reset that touches the three keys. In addition:

- Turning `agentStatus` off removes the sessions folder.
- Turning it on creates and watches the folder again. Records appear at each session's next event.

## Verification

- **`swift test --filter BridgeRequestTests`:** `agentStatus` decodes.
- **`swift test --filter AgentStatusStoreTests`,** on a temporary folder and settings file, with a stub `isRunning` and clock:
  - live records kept, and a stopped process's or an expired record deleted;
  - an unreadable record deleted;
  - replies for one repository only, with the times and a prompt task hidden while `taskDescriptions` is off;
  - `onChange` named only for the repository that changed, and not called when nothing changed;
  - `needsYouCount` across repositories, and 0 with Agent status off.
- **`swift test --filter SettingsBridgeTests`:**
  - turning `agentStatus` off removes the folder and empties the replies;
  - a `dockBadge` or `taskDescriptions` change refreshes the store;
  - a reset applies the defaults.
- **The suites:** `swift test` and `node --test 'web/test/**/*.test.js'`.
- **`scripts/build.sh debug`.**
- **Launch, asked first.** Install the build with `scripts/install.sh`. Use a scratch repo with a linked worktree, the README's hook entries, and Heres open on it.
  1. An interactive session in the linked worktree shows idle, then working on a prompt. A command needing permission shows needs you on both pages: the status on the main worktree's page counts it, and the switcher labels it. Approving it shows working, and the end of the turn shows done.
  2. An `AskUserQuestion` shows needs you until it is answered.
  3. With Dock badge on, the badge shows 1 while the session needs you, and clears once it doesn't.
  4. Quitting the session, and separately closing its terminal window, removes its status within 5 seconds.
  5. With Task descriptions on, a new session's first prompt shows in the tooltip. Turning the setting off hides it.
  6. Turning Agent status off hides every status and removes the sessions folder.

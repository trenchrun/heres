# Step 6 — Add to Claude App

## Goal

Settings' Setup section and the setup assistant offer Add to Claude App…. It opens `Heres.mcpb` in Claude's desktop app, whose own window installs it. The row says why when it can't: the Claude app isn't installed, or Heres isn't in an Applications folder, where the bundle's script looks.

## Files affected

- `Sources/GitCore/SettingsRequest.swift`: `addToClaudeApp`.
- `Sources/Heres/SetupChecks.swift`: the Claude app's state, and its bundle identifier.
- `Sources/Heres/SettingsBridge.swift`:
  - `SetupServices` gains finding the Claude app and opening a file with it;
  - the `setup` reply's `claudeApp`;
  - `addToClaudeApp`.
- `Sources/Heres/AppDelegate.swift`: the live services, from `NSWorkspace`.
- `web/js/setup-model.js`: `parseSetupReply` checks `claudeApp`. The Claude app row goes in `setupRows`, and under Claude Code's row in the assistant's Claude Code step.
- `web/js/words.js`: the row's texts, in both vocabularies.
- `web/js/settings.js`, `web/js/setup.js`: the row's action sends `addToClaudeApp`.
- `web/js/bridge.js`: the mock's `claudeApp` state, from `?claudeApp=notInstalled|elsewhere`, ready otherwise, and its `addToClaudeApp` reply, failing with `?claudeAppError`.
- `Tests/GitCoreTests/SettingsRequestTests.swift`, `Tests/AppTests/SetupChecksTests.swift`, `Tests/AppTests/SettingsBridgeTests.swift`, `web/test/setup-model.test.js`.
- `docs/settings.md`: the Claude app row.
- `docs/development.md`: the mock's `claudeApp` and `claudeAppError` parameters.
- `CLAUDE.md`: Architecture's Heres line gains the Claude app row. The rule on what the app runs gains: "and opens `Heres.mcpb` with the Claude app from Add to Claude App…, through `NSWorkspace`".

## Change surface

**The state.** This is a decision:

1. No app with the Claude app's bundle identifier: `notInstalled`.
2. Heres' bundle, with symbolic links resolved, isn't `~/Applications/Heres.app` or `/Applications/Heres.app`: `elsewhere`. This includes translocated and read-only copies.
3. Otherwise: `ready`.

```swift
enum ClaudeAppState: String, Sendable {
    case notInstalled, elsewhere, ready

    /// Claude's desktop app, `com.anthropic.claudefordesktop`.
    static let bundleIdentifier: String
    static func check(claudeApp: URL?, bundleURL: URL, home: URL) -> ClaudeAppState
}

let state = ClaudeAppState.check(claudeApp: setup.findClaudeApp(), bundleURL: setup.bundleURL, home: setup.home)
```

`SetupServices` gains:

```swift
/// The Claude app's location, nil when it isn't installed.
var findClaudeApp: () -> URL?
/// Opens a file with an app, as Finder's Open With does.
var open: (_ file: URL, _ app: URL) async throws -> Void
```

**The `setup` reply** gains `"claudeApp": {"state": "notInstalled" | "elsewhere" | "ready"}`. `parseSetupReply` rejects any other state, naming `claudeApp.state`.

**`addToClaudeApp`,** a Settings request with no params:

- **Order:** it checks the state again, then opens `Contents/Resources/Heres.mcpb` with the Claude app. Claude shows its own install window, which asks the user.
- **Reply:** `{}`.
- **Errors:**
  - `claudeAppMissing`: "The Claude app isn't installed."
  - `notInApplications`: "Move Heres to your Applications folder first: the Claude app runs Heres from there."
  - `openFailed`: "The Claude app couldn't open Heres' extension: <error>."
- There is no confirmation sheet: Claude asks before installing, and Heres changes nothing itself.

**The row,** after Claude Code's, with id `claudeApp`. Its title is "Claude app".

| State | Status | Detail | Action |
|---|---|---|---|
| `notInstalled` | Not installed | Install the Claude app to use Heres in its chat. | — |
| `elsewhere` | Not available | Move Heres to your Applications folder to add it to the Claude app. | — |
| `ready` | Available | Git terms: "Adds Heres' MCP tools to the Claude app's chat, which reads your review when you tell it “Check my Heres comments”. Claude asks before adding it." Plain words: "Lets Claude in the Claude app read your comments when you tell it “Check my Heres comments”. Claude asks before adding Heres." | Add to Claude App… |

- While the request runs, the action is busy, as Connect's is.
- **After it opens,** the detail adds "Finish in Claude's window." This stays until the page reads the setup again.
- **A failure** shows under the row, as other actions' failures do.
- **In the assistant,** the Claude Code step shows this row under Claude Code's, with the same states.

## Verification

Write the tests first.

- **Swift:** `swift test --filter SettingsRequestTests`, `--filter SetupChecksTests` and `--filter SettingsBridgeTests`; then `swift test`.
  - `addToClaudeApp` decodes with no params, and refuses params.
  - `ClaudeAppState.check`:
    - no app gives `notInstalled`, whatever Heres' place;
    - `~/Applications/Heres.app` and `/Applications/Heres.app` give `ready`, including through a symbolic link to either;
    - `~/Downloads/Heres.app` and a translocated path give `elsewhere`.
  - The bridge, with fake services:
    - the `setup` reply carries each state;
    - `addToClaudeApp` opens the bundle's `Heres.mcpb` with the found app only when `ready`;
    - each error code, with nothing opened for the first two;
    - an open failure's message.
- **Web:** `node --test web/test/setup-model.test.js`, then `node --test 'web/test/**/*.test.js'`.
  - `parseSetupReply` takes each state, and rejects an unknown one or a missing `claudeApp`.
  - The row, in each state and both vocabularies.
  - The assistant's Claude Code step holds both rows.
- **Build:** `scripts/build.sh debug`.
- **Mock-mode review:**
  - `settings.html?mock`, `?mock&claudeApp=notInstalled` and `?mock&claudeApp=elsewhere`: the row in each state, in Settings' vocabulary.
  - `?mock&claudeAppError`: the failure under the row.
  - `setup.html?mock` for a first launch in each mode: the Claude Code step with both rows.

The real Claude app is opened in step 7.

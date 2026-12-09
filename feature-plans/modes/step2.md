# Step 2: modes in the app

## Goal

The app keeps the modes file in a `ModeStore`, answers the pages' new requests, and tells every window when the modes change. It adds View ▸ Mode, hides and disables the menu items of tools that are off, and shows the Settings window at launch while no default mode is chosen.

## Files affected

| File | Change |
|---|---|
| `Sources/Heres/ModeStore.swift` | New: the main-actor store of `modes.json` |
| `Sources/Heres/AppDelegate.swift` | Creates the store and sends its changes to every window; the launch rule |
| `Sources/Heres/SettingsWindowController.swift` | `show(first:chooseMode:)` |
| `Sources/Heres/SettingsBridge.swift` | The modes kinds through the store |
| `Sources/Heres/Bridge.swift` | `mode`, `turnOnTool`, and the `modeChanged` event |
| `Sources/Heres/WorktreePage.swift` | Passes the store to its `Bridge` |
| `Sources/Heres/RepoWindowController.swift` | Takes the store; `modeChanged()`, `chooseMode(_:)`, `validateMenuItem(_:)` |
| `Sources/Heres/MainMenu.swift` | View ▸ Mode; each tool's menu items |
| `Tests/AppTests/ModeStoreTests.swift` | New |
| `Tests/AppTests/SettingsBridgeTests.swift` | The modes kinds |
| `Tests/AppTests/WorktreePageTests.swift` | The page's new init argument |
| `CLAUDE.md` | The `Sources/Heres` line of Architecture: the modes, View ▸ Mode and the first-launch question |

## Change surface

### `ModeStore`

```swift
@MainActor
final class ModeStore {
    init(fileURL: URL)
    /// Runs after each change the store writes.
    var onChange: (() -> Void)?
    /// The read failure's message, nil while the file reads.
    private(set) var failure: String?
    /// Whether launch asks for a mode: the file reads and holds no default.
    var needsModeChoice: Bool { get }
}
```

```swift
extension ModeStore {
    func mode(ofRepository key: RepoKey) -> (mode: Mode, own: Bool)
    /// The repository's tools; Engineering's defaults while the file can't be read.
    func tools(forRepository key: RepoKey) -> ResolvedTools
    func windowReply(forRepository key: RepoKey) -> [String: JSONValue]
    func setRepositoryMode(_ mode: Mode, forRepository key: RepoKey) throws(GitError)
    /// Turns a switch on in the repository's current mode.
    func turnOn(_ tool: String, forRepository key: RepoKey) throws(GitError)
    /// Answers a Settings page modes request.
    func reply(to request: SettingsRequest) -> BridgeReply
}
```

```swift
let tools = modes.tools(forRepository: key)
```

- The store reads the file at init and after each write. Every write goes through `ModeSettings`.
- A failed read keeps `failure` set and the last good settings unused: tools resolve to Engineering's defaults.
- `reply(to:)` answers `modes` with `settingsReply()`. The writes answer with the new `settingsReply()`. A read or write failure answers `failure(code: "modesFailed", message:)`, and Reset Modes (`resetModes`) is what recovers.
- A write that succeeds runs `onChange`. Any change can affect any repository through the default or a mode's tools, so `AppDelegate` sends `modeChanged()` to every window.

### Bridge events and requests

- `Bridge.Event.modeChanged` is sent to every page of every window. The page asks for `mode` again; that's step 3.
- `mode` answers `store.windowReply(forRepository: RepoKey(root: client.repo.commonDir))`.
- `turnOnTool` calls `store.turnOn`. It answers `{}`, or `failure(code: "modesFailed", …)`.
- `SettingsBridge` hands the five modes kinds to `ModeStore.reply(to:)` and the agent settings kinds to today's code.

### View ▸ Mode and the tools' menu items

- View ▸ Mode is a submenu with Engineering and Product, in the menu's names table. Each item's `representedObject` is the `Mode` raw value and its action is `RepoWindowController.chooseMode(_:)`.
- `validateMenuItem` checks the item of the front repository window's mode. The items are disabled without a repository window.
- Each item below belongs to a tool. While the window's repository doesn't have that tool active, the item is disabled and hidden. A hidden item doesn't take part in key-equivalent matching (`NSMenuItem.isHidden`), and a disabled item's key equivalent doesn't act, so the shortcut stays inactive even if the hidden state is stale. The hidden state is updated when the menu opens (`NSMenuDelegate.menuNeedsUpdate(_:)`) and when the key window or the modes change. Separators don't end up doubled or at a menu's edge.

  | Item | Tool |
  |---|---|
  | Edit ▸ Send Selection to Agent | `selection` |
  | Edit ▸ Add Comment, Send Review to Agent | `reviews` |
  | Edit ▸ Find… | `laneGraph` |
  | View ▸ Toggle Side-by-Side Diff | `lineDiff` |
  | View ▸ Toggle Uncommitted Changes | `uncommitted` |
  | View ▸ Previous Note, Next Note | `notes` |
  | View ▸ Previous Comment, Next Comment | `reviews` |
  | Repository ▸ Fetch | `fetch` |
  | Repository ▸ Pull | `pull` |
  | Repository ▸ Switch Branch… | `switch` |
  | Repository ▸ New Branch… | `newBranch` |
  | Repository ▸ Clean Up… | `cleanUp` |

```swift
/// The tool a menu item's action belongs to, nil for the items every mode keeps.
static func tool(for action: Selector) -> String?
```

### Launch

- `applicationDidFinishLaunching`:
  - Without a settings file, it writes the defaults as today and the launch is a first launch.
  - The Settings window shows when it's a first launch or `store.needsModeChoice` is true: `settingsWindow.show(first: isFirstLaunch, chooseMode: store.needsModeChoice)`.
- `show(first:chooseMode:)` loads `settings.html` with the query items `first` and `chooseMode` for the flags that are true. The page reads them in step 5. Until then it shows today's page.
- Heres ▸ Settings… keeps `show(first: false, chooseMode: false)`.
- The store's file is `ModeSettings.fileURL(besides: SelectionSnapshot.fileURL)`.

## Verification

- `swift test --filter ModeStoreTests`, on a temporary folder:
  - `needsModeChoice` with no file, a file with a default, and an unreadable file;
  - `onChange` after each write and not after a failed one;
  - Engineering's defaults and `failure` for an unreadable file;
  - `turnOn` writing to the repository's current mode;
  - `setRepositoryMode` clearing at the default's mode;
  - `tool(for:)` for every item of the table and nil for Refresh.
- `swift test --filter SettingsBridgeTests`: each modes kind's reply and its `modesFailed` failure, with the agent settings kinds unchanged.
- `swift test`; `scripts/build.sh debug`.
- **Launch, asked first** (it writes `modes.json` to the real Application Support folder):
  - At launch the Settings window shows, since no default is chosen.
  - Open a scratch repository and use View ▸ Mode ▸ Product: the check moves, Repository ▸ Switch Branch…, New Branch… and Clean Up… and Edit ▸ Send Selection to Agent are hidden, and ⌘B and ⇧⌘N do nothing. The page still answers ⌘↩ itself until step 4.
  - View ▸ Mode ▸ Engineering brings them back.

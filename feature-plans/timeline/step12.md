# Step 12: Repository ▸ Get Latest

## Goal

Repository ▸ Get Latest (⇧⌘L) runs Get latest in the shown page, shown while the tool is active, and titled in the window's words. The README describes Product mode. A launch checks Get latest end to end against a real remote.

## Files affected

| File | Change |
|---|---|
| `Sources/Heres/Bridge.swift` | The `getLatest` event |
| `Sources/Heres/RepoWindowController.swift` | `getLatest(_:)` sends it to the shown page; validated as Fetch's item is |
| `Sources/Heres/MainMenu.swift` | Repository ▸ Get Latest (⇧⌘L) after Pull, with the `getLatest` tool |
| `Sources/Heres/AppWords.swift` | `AppText.getLatest` in both tables |
| `Tests/AppTests/ModeStoreTests.swift` | The item's tool |
| `web/js/main.js` | The `getLatest` event runs step 11's sequence |
| README | Product mode among the features; Get Latest among the actions |

## Change surface

| Piece | Contract |
|---|---|
| `Bridge.Event` | `getLatest`, sent as `{ "type": "getLatest" }` like `fetch` |
| `RepoWindowController.getLatest(_:)` | Sends `.getLatest` to the shown page, as `fetchRemotes(_:)` sends `.fetch`; enabled as `fetchRemotes(_:)` is |
| Repository ▸ Get Latest | ⇧⌘L, after Pull; hidden while `getLatest` isn't active, by `MainMenu.tools` |
| `AppText.getLatest` | "Get Latest" in both tables |
| The page | On `getLatest`, runs Get latest when its state is enabled, as the button does; otherwise does nothing, as for `fetch` |

```swift
#selector(RepoWindowController.getLatest(_:)): "getLatest",
```

**README:**

- Features gains Product mode: the timeline of versions with drafts beside it, plain words, the drafts' folders, the agent's status as a sentence, and Get latest.
- "Your work stays yours" and Privacy list Get Latest among the actions that write and contact a remote.

## Verification

- `swift test --filter ModeStoreTests`: Get Latest's item belongs to `getLatest`.
- `swift test --filter AppWordsTests`: the new text is in both tables, with the same placeholders.
- `node --test 'web/test/**/*.test.js'`.
- `scripts/build.sh debug`.
- **Launch, asked first:** a debug build on a scratch clone, made behind its file:// remote by two commits.
  - In Product mode:
    - the fetch on open;
    - the label "Get Latest ↓2";
    - Repository ▸ Get Latest (⇧⌘L) brings in both versions, with one notice;
    - Fetch and Pull are hidden from the Repository menu.
  - In Engineering mode, the item is hidden until Get latest is turned on, then shows beside Fetch and Pull.

## Tests changed

| Test | Change | Reason |
|---|---|---|
| `ModeStoreTests.swift` `eachToolsMenuItemsBelongToIt` | Adds Get Latest's item | A new tool's menu item |

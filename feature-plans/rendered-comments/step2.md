# Step 2 — Screenshots in the app

## Goal

The page can ask the app for a screenshot of what the user sees in its own web view or in a preview side. The app crops it around a target, writes it as a PNG in Heres' screenshots folder, and gives back its path. It deletes the files a window wrote when the page discards them, when the window closes, and at quit. A new Screenshots switch in the Agent region, off in both modes for now, shows its context cost in Settings.

## Files affected

| File | Change |
|---|---|
| `Sources/GitCore/Modes.swift` | The `screenshots` switch in the Agent region after `reviews`, off in both modes; `costs.screenshotTokens` in the Settings reply |
| `Sources/GitCore/AgentSettings.swift` | `AgentCosts.screenshotWidth`, `screenshotHeight` and `screenshotTokens` |
| `Sources/GitCore/BridgeRequest.swift` | The `screenshot` and `discardScreenshots` requests |
| `Sources/Heres/Screenshots.swift` | New: the crop and PNG size rules, the window's ledger, the folder, and writing a PNG |
| `Sources/Heres/Bridge.swift` | Handles both requests; deletes the window's files on close |
| `Sources/Heres/SitePreview.swift` | A snapshot of a side |
| `Sources/Heres/AppDelegate.swift` | Removes the screenshots folder at quit |
| `web/js/tools.js`, `web/js/modes-model.js` | The tool's name, description and cost line |
| `web/js/bridge.js` | Mock replies to both requests |
| `Tests/GitCoreTests/ModesTests.swift` | The catalog, the defaults and the cost |
| `Tests/GitCoreTests/BridgeRequestTests.swift` | Decoding and refusals |
| `Tests/AppTests/ScreenshotsTests.swift` | New: crop, size, ledger, PNG written |
| `web/test/modes-model.test.js` | The row's description and cost line |
| `docs/settings.md` | The Screenshots tool |

`swift run make-fixtures` rewrites the recorded modes and Settings replies.

## Change surface

### The tool

- **The catalog entry.** `Tool(id: "screenshots", region: .agent)`, placed right after `reviews`. It's in neither mode's default switches. Step 4 turns it on in Product.
- **Names.**
  - `TOOL_NAMES.screenshots`: "Screenshots".
  - Description: "A picture of what you saw with each comment on rendered text or a page, which the agent reads."
- **The cost.**
  - `AgentCosts.screenshotWidth` is 1,200 and `screenshotHeight` is 900, in pixels.
  - `AgentCosts.screenshotTokens` is 1,419: ⌈1,200 / 28⌉ × ⌈900 / 28⌉ = 43 × 33, the vision docs' visual tokens at the cap. A test checks the product.
  - The Settings reply's `costs` gains `screenshotTokens`. `modes-model.js` requires it, as it requires the other costs.
- **The cost line:** "Costs up to about {n} tokens for each screenshot an agent reads.", with `screenshotTokens` rounded to the nearest hundred (1,400).

### Bridge requests

- `screenshot {view, rect}` → `{path}`:
  - `view`: `"page"`, the window's web view, or `"before"` or `"after"`, a preview side.
  - `rect`: `{x, y, width, height}`, the target in that view's viewport, in CSS px. Each value is finite, and `width` and `height` are above 0.
  - **Errors:**
    - `screenshotFailed`, with a message: the side isn't shown, the target is outside the visible area, the snapshot failed, or the write failed;
    - `windowClosed`.
- `discardScreenshots {paths: [string]}` → `{}`:
  - It takes 1 to 200 paths.
  - It deletes those this window wrote and forgets them. It ignores the others, so a page can't delete a file the window didn't write.
- Unknown keys are refused, naming the field, as for every request.

```swift
public enum ScreenshotView: String, Sendable { case page, before, after }

public struct ScreenshotRequest: Sendable, Equatable {
    public let view: ScreenshotView
    public let x: Double, y: Double, width: Double, height: Double
}

// BridgeRequest gains
case screenshot(ScreenshotRequest), discardScreenshots([String])
```

### The crop and the PNG

This is a decision, implemented in `Screenshots.swift` as pure functions:

1. **The visible area** is the view's bounds in CSS px: its size in points divided by its `pageZoom`.
2. **The crop** is the target's rectangle with 100 CSS px added on each side, clamped to the visible area. When the target lies wholly outside it, there's no crop, and the request fails.
3. **The PNG's size** is the crop's size in CSS px, one pixel per CSS px. When that's over the cap, it's scaled down, keeping its aspect, to fit `screenshotWidth` × `screenshotHeight`. It's never scaled up.
4. **The snapshot** takes the crop in the view's coordinates (CSS px × `pageZoom`) with `WKSnapshotConfiguration.rect` and `afterScreenUpdates` on. The image is drawn into a bitmap of the PNG's size and encoded as PNG.

```swift
enum ScreenshotCrop {
    /// The crop around a target in a view's visible area, both in CSS px; nil when the target is outside it.
    static func rectangle(target: CGRect, visible: CGRect) -> CGRect?
    /// The PNG's pixel size for a crop in CSS px: one pixel per CSS px, scaled down to fit the cap.
    static func pixelSize(of crop: CGSize) -> CGSize
}

let crop = ScreenshotCrop.rectangle(target: CGRect(x: 40, y: 300, width: 500, height: 60), visible: CGRect(x: 0, y: 0, width: 900, height: 700))
```

### Files and the ledger

- **The folder:** `screenshots/`, beside the state file (`SelectionSnapshot.fileURL`'s folder). Each file is `<UUID>.png`, under a new UUID. The folder is created on the first write.
- **The ledger:** each window's `Bridge` keeps a `ScreenshotLedger` of the paths it wrote.
  - `discardScreenshots` deletes the paths in it, and only those.
  - `close()` deletes every path still in it.
  - A missing file is fine. A delete that fails is logged, as the app's other cleanups are.
- **At quit,** `applicationWillTerminate` removes the folder, as it removes `notes/` and `replies/`.

```swift
struct ScreenshotLedger {
    mutating func record(_ path: String)
    /// The given paths this ledger holds, which it forgets.
    mutating func take(_ paths: [String]) -> [String]
    /// Every path it holds, which it forgets.
    mutating func takeAll() -> [String]
}
```

### SitePreview

- `snapshot(_ side: PreviewSide, rect: CGRect) async throws -> (image: NSImage, visible: CGRect)`.
- It fails when the side isn't framed, isn't visible, or is down.
- The caller crops with `ScreenshotCrop` before asking, so `rect` is the crop in CSS px.

### Mock bridge

- `screenshot` replies `{path: "/mock/screenshots/<n>.png"}`, numbered from 1.
- `?screenshotError` makes it fail with `screenshotFailed` and the message "The snapshot failed."
- `discardScreenshots` replies `{}`.
- Both keep their paths in `globalThis.heres.screenshots` as `{taken, discarded}`, for mock-mode reviews.

## Verification

- `swift test`:
  - **ModesTests:**
    - `screenshots` follows `reviews` in the Agent region;
    - off in both modes' defaults;
    - `screenshotTokens` equals ⌈1200 / 28⌉ × ⌈900 / 28⌉;
    - the Settings reply carries it.
  - **BridgeRequestTests:**
    - both requests decode;
    - refusals: an unknown `view`; a non-finite or non-positive `width`; unknown keys; no paths; over 200 paths; a path that isn't a string.
  - **ScreenshotsTests:**
    - the crop's margin;
    - clamping at each edge;
    - a target outside the visible area;
    - the pixel size below the cap, at the cap, and over it in each direction, keeping its aspect;
    - the ledger taking only what it recorded, and `takeAll`;
    - a drawn `NSImage` written as a PNG that decodes at the pixel size.
- `swift run make-fixtures`: only the modes and Settings fixtures change.
- `node --test`: `modes-model.test.js` checks the row's description and its cost line ("about 1,400 tokens").
- Mock-mode review of `settings.html?mock`: Screenshots shows under Agent, after Reviews, off in both modes, with its cost line.

## Left for later

- Asking for screenshots, and discarding them, from comments: steps 4 and 7.
- Turning the tool on in Product: step 4.
- The snapshot in the running app is checked at launch in steps 4 and 7, where the page first asks for one.

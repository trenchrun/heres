# Step 4 — The Settings window in the app

## Goal

Heres ▸ Settings… (⌘,) opens a window hosting the Settings page. Its bridge reads and writes `settings.json`, and rewrites the `heres-links` skill when `links` changes. At first launch, when `settings.json` is missing, Heres writes the defaults and opens the window with its introduction.

## Files affected

- `Sources/Heres/SettingsBridge.swift` (new): answers the page's `SettingsRequest`s.
- `Sources/Heres/SettingsWindowController.swift` (new): the Settings window and its web view.
- `Sources/Heres/WebView.swift`: `make` takes the page to load and the script handler.
- `Sources/Heres/RepoWindowController.swift`: its `WebView.make` call names `index.html` and its `Bridge`.
- `Sources/Heres/MainMenu.swift`: Settings… (⌘,) in the Heres menu.
- `Sources/Heres/AppDelegate.swift`: `showSettings(_:)`, the first-launch check, and the `SettingsBridge` built on step 2's `AgentSkills`.
- `Tests/AppTests/SettingsBridgeTests.swift` (new): the bridge's replies on temporary folders.
- `README.md`: a Settings section, the Prompt hook section's switch, and the skills paragraph's links setting.
- `CLAUDE.md`: the `Sources/Heres` architecture line.

## Change surface

### The bridge

```swift
/// Answers the Settings page's requests: reads and writes the agent settings file, and rewrites the skills when links change.
@MainActor
final class SettingsBridge: NSObject, WKScriptMessageHandlerWithReply {
    init(fileURL: URL, skills: AgentSkills)
    /// The reply to one decoded request.
    func reply(to request: SettingsRequest) -> BridgeReply
}

let bridge = SettingsBridge(fileURL: AgentSettings.fileURL(besides: SelectionSnapshot.fileURL), skills: skills)
```

- **The message body** is `{kind, params}`, as `Bridge` receives it, decoded with `SettingsRequest.decode`. A decoding error replies `BridgeReply(error)`.
- **The page** reaches the handler as `window.webkit.messageHandlers.heres`, so `bridge.js` runs unchanged.

| Request | Does | Replies |
|---|---|---|
| `.read` | `AgentSettings.read`; a missing file is the defaults, and nothing is written | `replyData(skillsFailure: skills.failure)` |
| `.update(changes)` | `AgentSettings.write`; when `changes` has `links`, then `skills.install(links:)` with the written value | the written settings' `replyData` |
| `.reset` | `AgentSettings.reset`, then `skills.install(links: true)` | the defaults' `replyData` |

A read or write error is `.failure(code: "settingsFailed", message:)`, with the message naming the file and key.

### The window

```swift
/// Owns the Settings window and the page in it.
@MainActor
final class SettingsWindowController: NSWindowController, NSWindowDelegate {
    init(bridge: SettingsBridge)
    /// Loads the page afresh, with its introduction when `first`, and brings the window to the front; only brings it forward when it is visible.
    func show(first: Bool)
}
```

- **The window:**
  - It is titled "Settings", and is closable and resizable, with a minimum size that fits the four rows.
  - It is centered the first time, then keeps its frame under the autosave name `settings`.
  - It is released only with the app.
- **The page:** `heres://app/settings.html`, and `settings.html?first` for the introduction.
- **Freshness:** each `show` while the window is hidden reloads the page, so it reads the file afresh.

### Web view

```swift
/// Returns a web view with the scheme handler and `handler` registered as `heres`, loading `page` under the web root.
static func make(webRoot: URL, page: String, handler: some WKScriptMessageHandlerWithReply) -> WKWebView
```

- `SchemeHandler.indexURL` becomes a function of the page's name, or the call site builds the URL from `SchemeHandler.scheme` and `host`.
- `Bridge.webView` is still set by its owner.

### Menu and launch

- **The Heres menu:**
  - It has About Heres, a separator, then Settings… with key equivalent "," and action `#selector(AppDelegate.showSettings(_:))`, and a separator before Hide Heres.
  - The action reaches the delegate through the responder chain, as File ▸ Open… does.
- **`AppDelegate`:**
  - It keeps the `AgentSkills` from step 2, one `SettingsBridge` and one `SettingsWindowController`, made when first needed.
  - `showSettings(_:)` calls `show(first: false)`.
- **First launch:**
  - At the end of launching, when `settings.json` doesn't exist, Heres calls `AgentSettings.reset` to write the defaults, then `show(first: true)`.
  - A failed write is logged with `NSLog`, and the window still shows. The page then reads the defaults from the missing file.
  - The Open panel of a launch without documents still shows beside the window.

### Docs

- **The README:**
  - A Settings section lists each setting, what it costs and what turning it off does, as the page states them.
  - It says Heres shows the settings at first launch and Heres ▸ Settings… (⌘,) opens them, and names `settings.json` in Heres' Application Support folder.
  - The Prompt hook section says Settings turns its delivery off.
  - The skills paragraph says turning Links unprompted off hides `heres-links` from Claude in new sessions.
- **`CLAUDE.md`:** the `Sources/Heres` line gains "the Settings window".

## Verification

- **`swift test --filter SettingsBridgeTests`,** on a temporary state folder and a stub bundled skills folder:
  - `.read` without a file gives the defaults and writes no file. With a file, it gives its values. A broken file gives `settingsFailed` naming the key.
  - `.update(["sizeLimit": 6000])` writes the file, keeps an unknown stored key, and leaves the installed `heres-links` as it was.
  - `.update(["links": false])` writes it and adds `disable-model-invocation` to the installed `heres-links`. `["links": true]` removes the line.
  - A missing bundled skill gives a reply whose `skillsFailure` names it, with the settings still written.
  - `.reset` writes the defaults, drops the unknown key and reinstalls `heres-links` without the line.
- **The suites:** `swift test` and `node --test 'web/test/**/*.test.js'`.
- **The build:** `scripts/build.sh`.
- **Launches, asked first.** Keep a copy of `settings.json` before starting, and restore it at the end.
  1. With `settings.json` moved aside, launch.
     - The Settings window opens with the introduction, and `settings.json` holds the defaults.
     - Quit and relaunch: the window doesn't open.
  2. ⌘, opens the window without the introduction.
     - Turning Links unprompted off adds `disable-model-invocation: true` to `skills/heres-links/SKILL.md` in Application Support. Turning it on removes it.
  3. Set the size limit to 6,000 and make a selection of many lines. `heres selection --all` prints at most 6,000 characters.
  4. Turn Prompt hook off and press ⌘↩ in a window. Then pipe `{"hook_event_name":"UserPromptSubmit","cwd":"<the repo>"}` into `heres hook`: it prints nothing, and `heres selection --wait` started before a second ⌘↩ still takes that one.
  5. Make `settings.json` invalid by hand, then reopen Settings: the error and Reset to Defaults show, and Reset restores the defaults.

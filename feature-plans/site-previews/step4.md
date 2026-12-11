# Step 4: The live pages in the app

## Goal

The app answers step 3's requests with two live `WKWebView`s per worktree page. Each has no bridge, and both share a non-persistent store. A scheme handler serves `heres-site://` from step 1's `GitClient.siteFile`. The views sit over the boxes the page reports and are scaled to the chosen width. They follow each other's address and scroll, and keep a site's navigation within its version. A site's scripts run in their own processes, so a stuck page doesn't stop the window.

## Files affected

| File | Change |
|---|---|
| `Sources/Heres/SiteSchemeHandler.swift` | New: serves `heres-site://`; answers each task once, never after it's stopped |
| `Sources/Heres/SitePreview.swift` | New: the two web views, their placement, zoom, navigation rules, following and events |
| `Sources/Heres/PreviewRules.swift` | New: the pure rules: responses, the task ledger, geometry, navigation policy, following |
| `web/js/preview-agent.js` | New: the script each preview page runs in its own content world |
| `Sources/GitCore/BridgeRequest.swift` | Decodes `preview`, `previewCommand` and `chooseSiteFolder` |
| `Tests/GitCoreTests/BridgeRequestTests.swift` | Their decoding and refusals |
| `Sources/Heres/Bridge.swift` | Answers the three requests; the `preview` event |
| `Sources/Heres/WorktreePage.swift` | A container holding the page's web view and the preview over it; owns the `SitePreview` |
| `Sources/Heres/RepoWindowController.swift` | Adds, shows, hides and removes `page.view` where it used `page.webView` |
| `Tests/AppTests/SitePreviewTests.swift` | New: the rules |
| `CLAUDE.md` | Architecture's Heres line |

## Change surface

### Decoding (`BridgeRequest`)

```swift
public enum PreviewSide: String, Sendable { case before, after }
public enum PreviewCommand: String, Sendable { case back, forward, reload }
/// A side to show: its site and address, its rectangle in CSS px of the page's viewport, and whether it shows.
public struct PreviewFrame: Sendable, Equatable {
    public let side: PreviewSide, location: SiteLocation, address: String, x: Double, y: Double, width: Double, height: Double, visible: Bool
}
public struct PreviewRequest: Sendable, Equatable { public let frames: [PreviewFrame]; public let siteWidth: Double }

case preview(PreviewRequest), previewCommand(PreviewCommand), chooseSiteFolder
```

The decoder refuses, naming the field:
- more than two frames, or a side twice;
- a `url` whose scheme isn't `heres-site`, or whose host `SiteLocation(host:)` refuses;
- an address that doesn't start with `/` or is over 4,096 characters. The address is the URL's path, query and fragment;
- non-finite numbers, a negative `x` or `y`, or a zero `width` or `height`;
- a `siteWidth` outside 200 to 4,000;
- an unknown command.

### Serving (`SiteSchemeHandler`)

```swift
/// Serves `heres-site://` from a worktree's git client.
@MainActor final class SiteSchemeHandler: NSObject, WKURLSchemeHandler {
    init(client: GitClient)
}
```

**Each task:**
1. It's recorded in the ledger.
2. The host is parsed with `SiteLocation(host:)`.
3. The address, the percent-encoded path and query, goes to `client.siteFile` off the main actor.
4. The result is mapped with `SiteResponse.make`.
5. The response is sent only if the ledger still holds the task, which it then drops.

`webView(_:stop:)` drops the task. WebKit raises an exception when a stopped or finished task is answered, so nothing is sent to a task the ledger doesn't hold.

**Responses** (`PreviewRules.swift`):

```swift
struct SiteResponse: Equatable { let status: Int; let headers: [String: String]; let body: Data }
extension SiteResponse { static func make(_ result: Result<SiteFile, GitError>?, address: String, method: String) -> SiteResponse }
/// The tasks started and not yet answered or stopped.
struct TaskLedger { mutating func start(_ id: ObjectIdentifier); mutating func stop(_ id: ObjectIdentifier); mutating func finish(_ id: ObjectIdentifier) -> Bool }
```

`result` is nil when the host was refused.

| Result | Status | Content type | Body |
|---|---|---|---|
| `file` | 200 | `siteContentType(of:)` | the bytes |
| `redirect(to:)` | 200 | `text/html; charset=utf-8` | a page whose `<meta http-equiv="refresh" content="0; url=…">` goes to the address, HTML-escaped |
| `notFound(page:)` | 404 | `text/html; charset=utf-8` | the folder's `404.html`, else Heres' page: "<address> isn't in this version of the site.", escaped |
| `tooLarge(size:)` | 413 | `text/plain; charset=utf-8` | "This file is over 16 MiB." |
| `contentsNotDownloaded` | 503 | `text/plain; charset=utf-8` | its message |
| another failure | 500 | `text/plain; charset=utf-8` | its message |
| a refused host | 400 | `text/plain; charset=utf-8` | the refusal |
| a method other than GET or HEAD | 405 | none | empty |

- Each response has `Content-Length`.
- HEAD sends the headers without the body.

### The preview (`SitePreview`)

```swift
/// A worktree page's website preview: two web views over the page, which follow each other.
@MainActor final class SitePreview {
    /// The container over the page's web view; it holds the sides and passes other clicks to the page.
    let view: NSView
    init(client: GitClient, page: WKWebView, onEvent: @escaping @MainActor (PreviewEvent) -> Void)
    func show(_ request: PreviewRequest)
    func perform(_ command: PreviewCommand)
    /// Stops both sides' pages and releases their views, as the page closes.
    func close()
}
struct PreviewEvent: Equatable { let side: PreviewSide; let state: PreviewState; let address: String?; let title: String?; let message: String? }
enum PreviewState: String { case loading, loaded, failed, stopped }
```

- **The web views** are created on the first request with frames, one per side. Each:
  - shares one `WKWebsiteDataStore.nonPersistent()` with the other;
  - has a `SiteSchemeHandler` for `heres-site`;
  - runs `preview-agent.js` from the bundle's `web/js` as a `WKUserScript` at document start, main frame only, in `WKContentWorld.world(name: "HeresPreview")`;
  - has a script message handler named `heresPreview` in that world only, reached through a weak proxy;
  - adds nothing to the page world;
  - is inspectable in debug builds.

  A failure to read the script shows on both sides as `failed`, with its message.
- **Placement** (`PreviewGeometry` in `PreviewRules.swift`):
  - A frame's rectangle is its CSS rectangle times the page's `pageZoom`, from the page's top left. The container is flipped and matches the page's bounds.
  - A side's `pageZoom` is its width in points divided by `siteWidth`.
  - A frame with `visible: false`, or a side with no frame, is hidden.
  - `frames: []` hides both sides and loads `about:blank` in them.
  - The container hides with the page when another worktree shows.
- **Loading.** A frame's URL loads only when it differs from the URL that side last loaded at a request. Each load sends `loading` with its address.
- **Navigation policy** (`PreviewPolicy` in `PreviewRules.swift`). It decides from the URL, whether the target is the main frame, a new window or a child frame, whether a link was clicked, and the side's host:

  | Navigation | Decision |
  |---|---|
  | Main frame, `heres-site` at the side's host, or `about:blank` | allow |
  | Main frame or new window, `http`, `https` or `mailto`, a clicked link | cancel, and open with `NSWorkspace` |
  | Child frame, `http`, `https`, `about:blank`, or `heres-site` at the side's host | allow |
  | Anything else: another version or scheme, a scripted pop-up | cancel |

  - The side's host is that of the URL it was last asked to load, set before the load starts.
  - A response WebKit can't show is cancelled, so nothing downloads.
- **Following** (`PreviewSync` in `PreviewRules.swift`) implements the summary's numbered rule:

  ```swift
  struct PreviewSync {
      mutating func requested(_ side: PreviewSide, address: String)
      /// A side reported an address: the address the other side should load, or nil.
      mutating func reported(_ side: PreviewSide, address: String) -> String?
      /// A side finished loading an address: the scroll position to restore, or nil.
      mutating func loaded(_ side: PreviewSide, address: String, host: String) -> CGPoint?
      mutating func scrolled(_ side: PreviewSide, to point: CGPoint)
  }
  ```

  - A follow loads the address at the other side's own host.
  - A reported scroll goes to the other side once it's loaded, through `callAsyncJavaScript` in the `HeresPreview` world.
- **Messages from the agent.** Only these are taken; anything else is ignored:
  - `{ kind: 'location', address, title }`, with an address starting with `/` and at most 4,096 characters. Titles are cut at 1,024.
  - `{ kind: 'scroll', x, y }`, with finite numbers.

  A location sends `loaded` with the address and title.
- **Failures.**
  - A failed load sends `failed` with the error's description. Cancellations and policy cancels aren't failures.
  - `webViewWebContentProcessDidTerminate` sends `stopped`.
- **Commands.**
  - `back` and `forward` act on both sides.
  - `reload` reloads both, and a stopped side loads its last URL again.

### The agent (`preview-agent.js`)

A classic script, not a module, run in the `HeresPreview` world of each preview page's main frame. It:
- posts `location` (`location.pathname + location.search + location.hash`, and `document.title`) at `DOMContentLoaded`, `hashchange` and `popstate`, and when a check every 500 ms finds the address changed;
- posts `scroll` with `scrollX` and `scrollY` at most once per animation frame while the page scrolls, except for scrolls it applied;
- defines `heresPreview.scrollTo(x, y)` in its world, which scrolls without posting. It ignores the scroll events that report the applied position, and any within 50 ms of applying it.

### The bridge and the page

- **`Bridge`:**
  - `preview` calls `SitePreview.show`, and `previewCommand` calls `perform`.
  - `chooseSiteFolder` shows an `NSOpenPanel` as a sheet: folders only, starting at the worktree's top level. It replies with the path relative to the top level (`''` for the top level itself), or null when cancelled.
  - A folder outside the worktree, after resolving symlinks, is refused: `invalidRequest` on `folder`, "isn't inside <worktree>".
- **`Bridge.Event`** gains `preview(PreviewEvent)`. It's sent as step 3's `preview` event, with null for absent fields.
- **`WorktreePage`** gains `view`: a container holding `webView`, which fills it, and `SitePreview.view` above it.
  - `close()` also closes the preview.
  - `RepoWindowController` uses `page.view` wherever it adds, hides, shows or removes a page. First responder stays `page.webView`.

### `CLAUDE.md`

The Heres line gains: "the website preview's web views over the page, with no bridge, a non-persistent store and the `heres-site://` scheme handler serving a version's files".

## Verification

- `swift test --filter SitePreviewTests`:
  - **`SiteResponse.make`:** each row of its table, HEAD without a body, and escaping in Heres' 404 page and the redirect page.
  - **`TaskLedger`:** a finished task can't finish again, a stopped task can't finish, and an unknown task can't finish.
  - **`PreviewGeometry`:** frames at page zoom 1 and 1.25, and each side's zoom at Desktop and Phone widths.
  - **`PreviewPolicy`:** each row of its table, with a clicked and a scripted `https` link in the main frame and in a new window, `heres://open…`, another version's host, `file:`, and a child frame's `https` embed.
  - **`PreviewSync`:**
    - a report the other side is loading isn't followed;
    - a report of the other side's current address isn't followed;
    - both sides asked for one address and both reporting it: no follow;
    - a scroll before the other side loaded is held;
    - a reload at a new host restores the scroll, and a new address doesn't.
- `swift test --filter BridgeRequestTests`: the three requests decoded, and each refusal.
- `swift test`: every suite passes.
- `scripts/build.sh debug`.
- **Launch, asked first:** the debug build on a scratch repository in the scratchpad.
  - **Its site at the top level:**
    - `index.html` and `plans.html` linking `styles.css`;
    - `about/index.html`, an image, and a `404.html`;
    - a link to `https://example.com`;
    - a script that saves to `localStorage`.
  - **Its commits:**
    1. the site;
    2. a change to `styles.css`;
    3. a change to `plans.html`;
    4. a page whose script never returns.
  - **Uncommitted:** an edit to `styles.css`.
  - **Checks**, in Engineering mode with Website preview turned on in Settings:
    - the styles commit: Home and plans.html listed; Before and After drawn at Desktop width, scaled to their boxes, then at Phone width;
    - side by side, and one at a time with Before/After;
    - scrolling one side scrolls the other;
    - clicking the About link in After takes both sides to `/about/` through the redirect;
    - a missing address shows `404.html`;
    - Back and Forward;
    - the `https` link opens in the default browser, and the preview stays;
    - the branches popover and the Clean Up dialog hide the sides while open;
    - another worktree's page hides them;
    - the commit with the endless script: its side never loads, and the history, the toolbar and the other side still respond;
    - the uncommitted changes: After reloads after an edit to `styles.css`, at the same address and scroll;
    - Other Folder… picking `about`, then Automatic.

## Left to later steps

View ▸ Toggle Website Preview, Preview in HTML files' headers, the one scroll's Website line and Product's default: step 5.

# Step 6 — Pins and selections in the live pages

## Goal

The website preview's pages report what the user marks, and show the comments the page sends them:

- the preview's script reports text selections;
- it runs pin mode, where a click pins an element instead of reaching the site;
- it draws numbered pins in an overlay the site can't style, finds each comment again as the page changes, and reports where each one is.

The app checks these messages, relays them to the page as `previewMark` events, and passes pin mode and pins to both sides, again after each load. Each loaded side also names the file it served.

## Files affected

| File | Change |
|---|---|
| `web/js/preview-agent.js` | Selection reports, pin mode, the pins overlay, finding comments again, pin clicks, Esc |
| `Sources/Heres/PreviewRules.swift` | `PreviewMessage`'s new kinds and their limits; `ServedFiles` |
| `Sources/Heres/SitePreview.swift` | Pin mode and pins sent to the script and kept per side; the new messages relayed; the served file on `loaded` |
| `Sources/Heres/SiteSchemeHandler.swift` | Records the file served for each address |
| `Sources/GitCore/BridgeRequest.swift` | `previewPinMode` and `previewPins` |
| `Sources/Heres/Bridge.swift` | Handles both requests; sends `previewMark` events and `file` on `preview` events |
| `Tests/AppTests/SitePreviewTests.swift` | The messages' parsing and refusals; `ServedFiles` |
| `Tests/GitCoreTests/BridgeRequestTests.swift` | Both requests' decoding and refusals |
| `web/test/preview-agent.test.js` | The script's new behaviors in its stub |

## Change surface

### The script's messages to the app

These are sent through the existing `heresPreview` handler in the `HeresPreview` world:

| Message | Sent when |
|---|---|
| `{kind: "selection", quote, rect, element}` | 150 ms after the selection settles on non-empty text in the document |
| `{kind: "selection", quote: null}` | Once, when a reported selection empties |
| `{kind: "pin", quote, rect, element}` | A click in pin mode |
| `{kind: "pins", pins: [{key, found, top}]}` | After finding comments again, when the result differs from the last sent |
| `{kind: "pinClicked", key}` | A click on a pin |
| `{kind: "pinModeEnded"}` | Esc in pin mode |

**The fields:**

- `quote`: the selection's text, or the pinned element's text, cut by the script to 4,000 code units. The page normalizes it.
- `rect`: `{x, y, width, height}` in the viewport, in CSS px: the selection's bounding rectangle, or the element's.
- `element`: `{tag, index, id, classes, path, html}`:
  - `tag`: the element's local name;
  - `index`: its position in `document.getElementsByTagName(tag)`;
  - `id` and `classes`: its `id` and `class` attributes, or null;
  - `path`: its CSS path;
  - `html`: its outer HTML with whitespace runs as one space, cut to 500.

  For a selection, it's the closest element holding the whole range.
- `key`: a comment's key (an integer), or null for an editor's pending pin.
- `top`: the pin's top in the document, in CSS px.

**The CSS path** is a decision:

- Steps run from the element up to, not including, `html`.
- Each step is `tag#id` when that id is unique in the document, which ends the path. Otherwise it's `tag:nth-of-type(n)` among its siblings of that tag.
- Steps are joined by ` > `.
- A path over 500 code units keeps its steps nearest the element that fit.

### `PreviewMessage`

It gains the new kinds. A message of the wrong shape or over a limit is dropped, as invalid messages are today.

```swift
struct PreviewElement: Equatable { let tag: String; let index: Int; let id: String?; let classes: String?; let path: String; let html: String }
struct PreviewMark: Equatable { let quote: String?; let rect: CGRect; let element: PreviewElement? }
struct PinReport: Equatable { let key: Int?; let found: Bool; let top: Double }

enum PreviewMessage {
    case location(address: String, title: String?), scroll(CGPoint)
    case selection(PreviewMark?), pin(PreviewMark), pins([PinReport]), pinClicked(key: Int?), pinModeEnded
}
```

**Limits:**

- `tag`: 1 to 64 characters, matching `[a-z][a-z0-9-]*`.
- `index`: 0 to 1,000,000.
- `id` and `classes`: at most 500 each.
- `path`: 1 to 500.
- `html`: at most 500.
- `quote`: at most 4,000.
- `rect`: finite, with non-negative width and height.
- `pins`: at most 101 entries.
- A pin's `key`: null, or 1 to `Int32.max`.

### Bridge requests and events

- **`previewPinMode {on}`** → `{}`. It sets pin mode in both framed sides. `windowClosed` when there's no preview.
- **`previewPins {side, pins, reveal?}`** → `{}`:
  - `pins`: at most 101 entries of `{key, number, quote?, element?: {path, html}, current}`:
    - `key`: an integer from 1, or null;
    - `number`: an integer from 1, or null;
    - `quote`: at most 1,000;
    - `path` and `html`: at most 500 each;
    - `current`: a Bool.
  - `reveal`: a key whose pin the side scrolls to the middle of its view.
  - Unknown keys are refused.
- **`preview` events** gain `file`, a repository path or null, beside `address` on `loaded`.
- **The new `previewMark` event:** `{type: "previewMark", kind, side, ...}`, carrying each message above with its fields. The page ignores event types it doesn't handle, so the current page is unaffected.

```swift
// BridgeRequest gains
case previewPinMode(Bool), previewPins(PreviewPinsRequest)
```

### SitePreview

- **Per side, it keeps** the latest pins, `reveal`, and the pin mode. It gives them to the script:
  - when they change;
  - after each load: on `didFinish`, and on a `location` message for a same-document navigation;
  - through `heresPreview.setPinMode(on)`, `heresPreview.showPins(pins)` and `heresPreview.revealPin(key)`, in its content world.
- **It turns pin mode off on both sides** after a `pin` or `pinModeEnded` message from either side.
- **On a `location` message,** it adds the served file to the `loaded` event, from `ServedFiles` and the side's URL.

### The served file

```swift
/// The repository file served for each recent address of the preview's sites, newest 64 kept.
struct ServedFiles {
    mutating func record(_ url: URL, file: String?)
    func file(for url: URL) -> String?
}
```

- **The key** is the URL's host, path and query; the fragment is ignored.
- **What's recorded,** from the `SiteFile` that `SiteSchemeHandler` serves:
  - `.file` → its path;
  - `.notFound(page:)` with a page → the site folder's `404.html` path;
  - anything else → nil.
- **One instance** is shared by both sides through the handler.

### The script

- **Listeners.** At document start, it adds capturing listeners on `window` for:
  - `pointerdown`, `pointerup`, `mousedown`, `mouseup`, `click`, `auxclick`, `dblclick` and `contextmenu`;
  - `keydown`;
  - `pointermove`.

  They act only while pin mode is on. Being first on `window`, they come before every listener of the site.
- **Pin mode.**
  - The pointer's element gets an outline in the overlay.
  - A pointer or mouse event is prevented and stopped (`preventDefault`, `stopImmediatePropagation`).
  - A `click` posts `pin`, draws a pending pin on the element, and leaves pin mode.
  - Esc leaves pin mode and posts `pinModeEnded`.
- **The overlay.**
  - It's one element appended to `document.documentElement`, holding a closed shadow root, with `pointer-events: none`, except on pins.
  - Pins sit at their element's top left, or at the start of their quote's range, in document coordinates, and follow resizes.
  - A click on a pin posts `pinClicked` and is stopped there.
  - When the overlay leaves the document, it's appended again on the next check.
- **Finding comments again** follows the summary's "Finding a comment on a page". It runs:
  - after `DOMContentLoaded` and `load`;
  - after DOM changes outside the overlay, at most once each 500 ms;
  - after `showPins`;
  - after resizes.

  It posts `pins` when the result changes.
- **The current pin** is drawn more strongly. `revealPin(key)` scrolls its pin to the middle of the view, which the other side follows as any scroll.

## Verification

- `swift test`:
  - **SitePreviewTests:**
    - each new message parsed;
    - each limit refused;
    - a selection with `quote: null`;
    - `pins` over 101;
    - a key of 0;
    - `ServedFiles`: recording, ignoring the fragment, the 64-entry cap dropping the oldest, and each `SiteFile` mapped to its path.
  - **BridgeRequestTests:** `previewPinMode` and `previewPins` decoded, each refusal naming its field, and `reveal` optional.
- `node --test` (`preview-agent.test.js`, with a small tree of element-like objects in the stub):
  - the selection message after its delay, and the null one once;
  - the CSS path with a unique id, with `nth-of-type`, and cut to its last steps;
  - pin mode: a click prevented and stopped and posted as `pin`; nothing stopped outside pin mode; Esc posting `pinModeEnded`;
  - finding again: a pin by path and HTML, by tag and text, and not found; a quote inside its element, elsewhere, and not found;
  - `pins` posted only when changed;
  - the overlay appended again after removal.
- `scripts/build.sh debug`.

## Left for later

- The Website view's margin, Pin and Comment, and the page's handling of `previewMark`: step 7, which also checks all this at launch.

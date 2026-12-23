# Step 4: The live page in the app

## Goal

The After side loads the running server's page in the app, under the static preview's safety rules, and stays current as files change.

## Files affected

| File | Change |
|---|---|
| `Sources/GitCore/BridgeRequest.swift` | A frame's site is a version's files or a server |
| `Sources/Heres/PreviewRules.swift` | Navigation by origin; `updatesItself` in the location message |
| `Sources/Heres/SitePreview.swift` | Loads a server's side; its certificates |
| `Sources/Heres/SiteSchemeHandler.swift` | Refuses requests from a page that isn't `heres-site`'s |
| `Sources/Heres/Bridge.swift` | `updatesItself` in the `preview` event |
| `web/js/preview-agent.js` | Reports `updatesItself` |
| `web/js/bridge.js` | The mock's event carries it |
| `web/js/main.js` | Reloads by the rule |
| `Tests/GitCoreTests/BridgeRequestTests.swift` | Frames with server URLs |
| `Tests/AppTests/SitePreviewTests.swift` | Navigation and the message |
| `web/test/preview-agent.test.js` | `updatesItself` |
| `CLAUDE.md` | Architecture's Heres line: previews of a running server |

## Change surface

### A frame's site

```swift
/// What a preview side shows: a version's files, or a server running on this Mac.
public enum PreviewSite: Sendable, Hashable {
    case files(SiteLocation), server(ServerOrigin)
}
```

- `PreviewFrame.site` replaces `location`, and its `url` is built from either.
- `url` is decoded as `heres-site://` as today, or as `http` or `https` at an address `ServerOrigin` accepts. The rules on the address's start and length apply to both. Anything else is refused, naming `url`.

### Navigation

```swift
/// The decision for a navigation to `url`; `site` is what the side was last asked to load, nil before the first load.
static func decide(_ url: URL, target: Target, clicked: Bool, site: PreviewSite?) -> Decision
```

Files keep today's table. For a server:

| Target | Own site | Another address |
|---|---|---|
| Main frame | allowed | a clicked `http`, `https` or `mailto` link opens in the browser; anything else is cancelled |
| New window | loads in the side when clicked | as above |
| Child frame | allowed | as today |

- **Own site** is the server's port at any host `ServerOrigin` accepts, over `http` or `https`, so a redirect from `localhost` to `127.0.0.1` stays in the side.
- `heres-site` addresses are cancelled in a server's side, and a server's in a version's.

### The side

- Back, Forward, Reload, following and the finished load compare the side's site where they compare the `heres-site` scheme or host today. A server's side has no other side to follow.
- **Certificates:** a server-trust challenge is accepted when the side shows a server and the host is local. Every other challenge gets the default handling.
- **The scheme handler** answers 400, without reading a file, when the request's main document isn't a `heres-site` page. A server's page can't read versions' files.
- A server's loaded page has no served file, so the event's `file` is null.
- The storage stays the page's non-persistent store, so a login lasts until the window's page closes.

### `updatesItself`

The page script's `location` message gains `updatesItself`: whether a script of the document has a path of `/@vite/client` or one under `/_next/`. The parser takes a missing or non-boolean value as false. The `preview` event of a loaded side carries it.

### Reloading

`main.js` applies [the reload rule](summary.md#the-reload-rule) through `reloadsPage`, on `workingTree` events while a server's side is shown. It reads `activity` for a page that doesn't update itself, and reloads with `previewCommand`. The lookup 3 seconds later compares `instance` with the one at the reload, and reloads at most once more. A version's files reload as today.

## Verification

- `swift test`:
  - frames: accepted server URLs, and each refusal: another host, a user name, a missing port that defaults, an address over the limit;
  - navigation: each cell of the table, another port, a `heres-site` address in a server's side, and today's cases for files unchanged;
  - the location message with, without and with a malformed `updatesItself`.
- `node --test web/test/preview-agent.test.js`: Vite's script, Next.js' script, a page with neither, and a script whose query only mentions one.
- `scripts/build.sh debug`.
- **Launch, asked first,** on scratch projects outside any user repository, with their servers started by hand and stopped after:
  - a Vite and a Next.js site: the page shows, an edit appears without losing a filled field, and widths and navigation work;
  - a plain Node server without live reload that writes a git-ignored log for each request: an edit reloads it once, and it doesn't loop;
  - two worktrees of one repository, each with its server: each shows its own;
  - stopping the server shows that it isn't running after Reload, and starting it brings the page back;
  - a self-signed `https` server, and a `*.localhost` address, through `url` in `launch.json`;
  - a static site: Before and After as today.

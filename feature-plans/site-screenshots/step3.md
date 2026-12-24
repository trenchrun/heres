# Step 3: Taking pictures

## Goal

After each version, while its site's server runs, Heres takes and keeps the wanted pages' pictures, with the Website view closed and the window covered too.

## Files affected

| File | Change |
|---|---|
| `Sources/Heres/SitePictureTaker.swift` | New: loads a page out of sight and takes it at both widths |
| `web/js/picture-agent.js` | New: the scripts the taker runs in a page |
| `Sources/GitCore/BridgeRequest.swift` | `takeSitePicture`, `keepSitePicture` |
| `Sources/Heres/Bridge.swift` | Answers them, holds a taken picture, calls into a hidden page after a reply |
| `Sources/Heres/WorktreePage.swift` | Tells the bridge when files change |
| `Sources/Heres/AppDelegate.swift` | One taker for all windows |
| `web/js/picture-run.js` | New: the run |
| `web/js/main.js` | Starts runs; remembers viewed pages |
| `web/js/bridge.js` | The mock's replies |
| `Tests/GitCoreTests/BridgeRequestTests.swift` | The requests |
| `Tests/AppTests/SitePictureTakerTests.swift` | New |
| `web/test/picture-run.test.js` | New |
| `web/test/picture-agent.test.js` | New |
| `CLAUDE.md` | Architecture's GitCore and Heres lines; what Heres contacts |
| `README.md` | Privacy: the pages taken after a version |

## Change surface

### Requests

| Request | Params | Reply |
|---|---|---|
| `takeSitePicture` | `{hash, origin, address}`: an origin `ServerOrigin` accepts, and an address under the preview's limits | `{id, address}`: the address it ended at, without a fragment; `id` null for status 404 or 410 |
| `keepSitePicture` | `{id}` | `{}`; fails with `pictureGone` when it isn't held |

A page that can't be taken fails with `pictureFailed` and a message.

- A bridge holds one picture. The next take replaces it, and closing the page drops it.
- `keepSitePicture` files the picture under the tree of the `hash` it was taken for.

### The taker

```swift
/// Takes pictures of a local server's pages in a web view outside any window, one page at a time for all windows.
@MainActor
final class SitePictureTaker {
    func take(_ address: String, from origin: ServerOrigin) async throws(PictureFailure) -> TakenPicture?
}

let taken = try await taker.take("/about", from: origin)
```

- `TakenPicture` has the final address, a JPEG per width, and the widths cut at 16,000 CSS px.
- It follows [Taking a page](summary.md#taking-a-page). Navigation goes through `PreviewPolicy` and `acceptsCertificate` as the live side's does. Pop-ups, downloads and dialogs are refused.
- A redirect to another site fails the page: its picture isn't the site's.
- A closed bridge's waiting takes are cancelled.
- The process holds an activity (`ProcessInfo.beginActivity`) while a page is taken, so App Nap doesn't stop it.
- JPEG encoding runs off the main actor.

### Still files

The bridge waits before a take, as [the run](summary.md#the-run) says: 2 seconds since the worktree's last file change, at most 10 in all. The wait is a pure rule in `SitePictureTaker.swift`, tested without a clock.

### Hidden pages

After replying to a page whose window isn't visible (`occlusionState`), or that has no window, the bridge runs an empty script in it.

### The run

```js
/** Takes a version's wanted pages one by one; `deps` holds the bridge's request and what the page knows. */
export function pictureRunner({ request, plan, isCurrent, onKept, onFailed })
```

```js
const pictures = pictureRunner({ request: bridge.request, plan: picturePlan, isCurrent: stillNewest, onKept, onFailed });
pictures.check();
```

- `plan()` gives `{hash, origin, pages}`, or null when no run is due. `isCurrent(hash)` reads the uncommitted changes again.
- `check()` starts a run, or marks a running one to check again at its end.
- Order per page: take, `isCurrent`, keep. A run ends when `isCurrent` is false.
- An address counts as tried for its version once its take was answered, kept or not, except when the run ended on it.
- A failed page goes to `onFailed` and the run goes on. A failed `isCurrent` ends it.

### Wiring in `main.js`

- A check follows the loads of the uncommitted changes and the history, a change of the site's choice, and a mode change.
- The plan needs `sitePreview` and `sitePictures` on, `newestVersion()` unchanged, and `siteSource` giving a server. It reads the newest version's own site facts and changes, whatever is selected, and looks the servers up with the view closed too.
- Kept pictures and failures are held per version for step 4.
- `prefs.window.sitePages` is updated by `viewedPages` when a live After page loads. Older versions ignore the key.

### `CLAUDE.md`

The edits the summary lists, and nothing else.

## Verification

- `swift test`:
  - the requests, with each refusal: a remote origin, a long address, an unknown key;
  - a held picture kept once, replaced, and dropped on close;
  - the waiting rule: still files, one change, constant changes;
  - tiles' positions for heights below, at and over one window, and at the cap; the pixel sizes.
- `node --test`:
  - the run: order, a change during a page, a version replaced, a page without a picture, a failure, a check during a run, a page tried once;
  - the agent script: sticky and fixed elements, an open shadow root, endless and scroll-tied animations.
- `scripts/build.sh debug`.
- **Launch, asked first,** on scratch projects outside any user repository, with their servers started by hand and stopped after. Checked by the files in `site-pictures`:
  - a Next.js site with a reveal on scroll, a sticky header and a fixed banner: a commit gives whole pages at both widths, with the view closed;
  - the same with Heres' window covered by another for the whole run;
  - an edit during a run ends it, and nothing is filed for the edited files;
  - a Vite site: home, and a page viewed in the preview;
  - with the switch off, the server's log shows no visit after a commit.

## Left for later

The pictures aren't shown until steps 4 and 5.

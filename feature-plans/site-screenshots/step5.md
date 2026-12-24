# Step 5: Pictures in the app, and comments on them

## Goal

The app shows kept pictures in the preview's sides, scrolling and moving with the live page, and the user comments on them.

## Files affected

| File | Change |
|---|---|
| `Sources/GitCore/BridgeRequest.swift` | `PreviewSite` gains pictures; a frame's URL |
| `Sources/Heres/PictureSchemeHandler.swift` | New: serves `heres-picture` |
| `Sources/Heres/PreviewRules.swift` | The served page; navigation, history and following for pictures |
| `Sources/Heres/SitePreview.swift` | Loads a picture's side; no pins in it |
| `Sources/Heres/WorktreePage.swift` | Registers the handler |
| `web/js/site-comments.js` | A picture's page and place |
| `web/js/main.js` | Comments on a picture; opening one |
| `web/js/site-view.js` | Pin's state |
| `Tests/GitCoreTests/BridgeRequestTests.swift` | Frames with a picture's URL |
| `Tests/AppTests/SitePreviewTests.swift` | The served page, navigation, following |
| `web/test/site-comments.test.js` | Comments on pictures |
| `docs/settings.md` | Website preview and Version pictures |
| `README.md` | Product mode |
| `docs/modes-roadmap.md` | 7.1 and 7.2 in the order; the size limit settled |

## Change surface

### A frame's site

```swift
public enum PreviewSite: Sendable, Hashable {
    case files(SiteLocation), server(ServerOrigin), pictures(CommitHash)
}
```

`url` also accepts `heres-picture://<hash>` with an address, under the existing rules on addresses. The hash is a full one, as elsewhere.

### The served page

```swift
/// The response for a picture's page: both widths' images in one HTML page, or a page saying there's no picture.
static func picture(_ kept: (SitePicture, [Int: Data])?, address: String) -> SiteResponse
```

- The images are in the page as data URLs, and the page's width picks the one to show: the phone's up to 600 px, else the desktop's. The image fills the width, so heights match the live page's.
- The page has no script and links nothing. Its content policy allows only its own images and style.
- A missing picture answers 404 with a plain page. The view covers it with step 4's message.
- The handler finds the pictures by the version's tree, answers each task once, and only for a `heres-picture` main document.

### Navigation and following

- A picture's side allows only its own version's pages in the main frame. Every other address is cancelled in it, and `heres-picture` addresses are cancelled in other sides.
- Back and Forward may return to any version's pictures, as with files.

| One side | Other side | Address |
|---|---|---|
| files | files | each follows the other, as today |
| pictures | pictures | each follows the other |
| live | pictures | the pictures follow the live page |

Scrolling is synced in every case. The fragment is dropped when a picture follows.

### Comments

- `sidePage` gives `{ page }` for a picture as for a live page. The comment is on the shown side's version, with a screenshot of the visible part.
- `isOnLivePlace` also holds for a version whose pictures the page knows, so opening such a comment opens the Website view at its page.
- Pin is offered while a side is live or from files, and pin mode runs in those sides only. With pictures alone, it's hidden.
- Comments on a live page made at a version show on that version's pictures too, in the margin. Those with a pin show as "changed since" does today, since a picture has no elements.
- Agents see no new field.

### Docs

- `docs/settings.md`: when pictures are taken, of which pages, where they're kept and the limit, what each side shows, and the switch.
- `docs/modes-roadmap.md`: 7.1 Done with its pull request; 7.2 linked to this plan and Planned, until its own pull request exists; the size limit leaves the open items.

## Verification

- `swift test`:
  - frames: a picture's URL, a short hash, a missing address;
  - the served page: both widths, an address and a title that need escaping, no picture;
  - navigation: a picture's own page, another version's, a server's and a web address; history across versions;
  - following: each row of the table; today's cases for files unchanged.
- `node --test web/test/site-comments.test.js`: a comment on each side's picture; a live page's comment on its version's pictures; one with a pin; a version without pictures.
- `scripts/build.sh debug`.
- **Launch, asked first,** on a scratch Next.js project with three versions whose pictures were taken by step 3:
  - the live page beside the version before: scrolling, following a link, Phone width and One at a time;
  - two versions' pictures, with the server running and stopped;
  - a page one version lacks;
  - a comment on a picture reaches `heres review` with its address and screenshot, and opens again from its card;
  - a static site's Before and After, as today.

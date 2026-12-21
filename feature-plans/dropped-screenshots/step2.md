# Step 2 — Pictures in the app

## Goal

The app turns a file the user gives into a picture for a comment, and writes the outlined copy of a marked one. Three bridge requests do it:

- `importPicture`, from a dropped or pasted file's bytes;
- `choosePicture`, from the Open panel;
- `markPicture`, the outline.

Each picture is read upright, scaled down to the screenshots' cap, stripped of its metadata and written to the screenshots folder under the window's ledger. The mock bridge answers the same requests from a drawn phone screen.

## Files affected

| File | Change |
|---|---|
| `Sources/GitCore/BridgeRequest.swift` | `importPicture`, `choosePicture`, `markPicture`; `pictureBytesLimit`; `discardScreenshotsLimit` 400 and `copyScreenshotsLimit` 200 |
| `Sources/Heres/Pictures.swift` | New: reading, turning, scaling and writing a picture, and the outlined copy |
| `Sources/Heres/Bridge.swift` | Answers the three requests off the main actor, records their files in the ledger, runs the Open panel as a sheet |
| `Sources/make-fixtures/main.swift` | Records `picture.json`: a drawn phone screen |
| `web/test/fixtures/picture.json` | New, written by `make-fixtures` |
| `web/js/bridge.js` | The mock's replies to the three requests, and `?pictureError` |
| `Tests/GitCoreTests/BridgeRequestTests.swift` | Decoding and refusals of the three requests; the raised limits |
| `Tests/AppTests/PicturesTests.swift` | New: each rule on generated images |
| `web/test/bridge.test.js` | The mock's replies |
| `docs/development.md` | The mock picture and `?pictureError` |
| `CLAUDE.md` | Architecture's Heres and make-fixtures lines |

## Change surface

### Requests (`BridgeRequest.swift`)

```swift
case importPicture(Data), choosePicture, markPicture(path: String, rect: PictureRect)

/// The most bytes of a file `importPicture` and `choosePicture` read: 20 MiB.
public static let pictureBytesLimit = 20 << 20
```

| Request | Params | Rules |
|---|---|---|
| `importPicture` | `{content}` | Standard base64, decoded to 1 to `pictureBytesLimit` bytes. A string longer than that limit's base64 is refused before decoding |
| `choosePicture` | `{}` | No keys |
| `markPicture` | `{path, rect: {x, y, width, height}}` | `path` by `ReviewPicture`'s path rules, `rect` by `PictureRect`'s, fields named `path` and `rect.x` |

- Unknown keys are refused, as for every request.
- `discardScreenshotsLimit` becomes 400: a screenshot, a picture and its outlined copy for each of 100 comments, and the editor's.
- `copyScreenshotsLimit` becomes 200: a screenshot and a picture for each comment.

Example call site:

```swift
case .markPicture(let path, let rect): return await markPicture(at: path, rect: rect)
```

### Replies and errors (the bridge)

| Request | Reply |
|---|---|
| `importPicture`, `choosePicture` | `{path, width, height, content}`: the written PNG's absolute path, its pixel size, and its bytes in base64 |
| `choosePicture`, cancelled | `{cancelled: true}` |
| `markPicture` | `{path}`: the outlined copy |

| Code | When | Message |
|---|---|---|
| `pictureTooLarge` | over 20 MiB, or its first image over 50 megapixels | "The picture is too large: Heres takes pictures up to 20 MB and 50 megapixels." |
| `pictureUnreadable` | ImageIO reads no image from it, or the chosen file can't be read | "This file isn't a picture Heres can read.", or "The file couldn't be read: {error}" |
| `pictureFailed` | the PNG can't be drawn or written; the mark is outside the picture | "The picture couldn't be saved: {error}", or "The marked area is outside the picture." |
| `pictureGone` | `markPicture`'s path isn't in the window's ledger, or its file is gone | "The picture is gone: Heres deletes pictures when their review or window closes." |
| `windowClosed` | the window closed meanwhile; a file written meanwhile is deleted | as today |

- **The Open panel** runs as a sheet on the window, as `chooseSiteFolder`'s does:
  - one file, no folders;
  - `allowedContentTypes: [.image]`;
  - message "Choose a picture to add to your comment.", prompt "Add".

  The file's size is checked before it is read.
- **The ledger.** Every written path is recorded in the window's `ScreenshotLedger`. `markPicture` reads only a ledger path, with `held`. `discardScreenshots` and `copyScreenshots` serve pictures as they serve screenshots.

### `Pictures.swift`

```swift
/// A picture written to the screenshots folder: its file, pixel size and PNG bytes.
struct WrittenPicture: Sendable { let url: URL; let width: Int; let height: Int; let png: Data }

/// A picture refused or not written: the bridge's error code and the message the page shows.
struct PictureFailure: Error, Sendable { let code: String; let message: String }

/// Reads the pictures users add to comments and writes them, and their outlined copies, as PNGs.
enum Pictures {
    static let maxPixels = 50_000_000
    /// Reads a file's bytes, turns its first image upright, scales it down and writes it as a new `<UUID>.png` in `folder`.
    static func importPicture(_ data: Data, into folder: URL) throws(PictureFailure) -> WrittenPicture
    /// Writes a copy of the PNG at `url` with `rect` outlined, as a new `<UUID>.png` in `folder`.
    static func markPicture(at url: URL, rect: PictureRect, into folder: URL) throws(PictureFailure) -> URL
    /// The long side, in pixels, that a picture of this upright size is scaled to.
    static func longSide(width: Int, height: Int) -> Int
    /// The widths in pixels of the outline's red and white bands, for a picture whose long side is `longSide`.
    static func bandWidths(longSide: Int) -> (red: Int, white: Int)
}
```

- Only `Sendable` values cross into and out of these functions, so the bridge runs them off the main actor without passing a `CGImage` between actors.
- **Reading a picture.** This is a decision:
  1. Data over `BridgeRequest.pictureBytesLimit`: `pictureTooLarge`.
  2. `CGImageSourceCreateWithData`. No image at index 0: `pictureUnreadable`.
  3. The pixel size and orientation come from `CGImageSourceCopyPropertiesAtIndex`, before decoding. Over `maxPixels`: `pictureTooLarge`. Orientations 5 to 8 swap the width and height.
  4. `longSide(width:height:)` of the upright size: the long side times `min(1, 1,200 ÷ long, 900 ÷ short)`, rounded. 1,179 × 2,556 gives 1,200; 2,000 × 2,000 gives 900; 1,000 × 1,250 gives 1,125; 300 × 200 gives 300.
  5. `CGImageSourceCreateThumbnailAtIndex` with `kCGImageSourceCreateThumbnailFromImageAlways`, `kCGImageSourceCreateThumbnailWithTransform` and `kCGImageSourceThumbnailMaxPixelSize` set to that long side.
  6. The image is encoded as PNG with `CGImageDestinationAddImage` and no properties, so no metadata is carried over. It is written to `<UUID>.png` in the folder, created when missing, without overwriting.
- **The outline.** This is a decision:
  1. Read the PNG at the URL.
  2. A mark whose right or bottom edge passes the picture is refused: `pictureFailed`.
  3. `bandWidths(longSide:)`: red is `max(2, round(long ÷ 300))`; white is `max(1, round(red ÷ 2))`.
  4. Draw the picture. Around the mark, fill a red (#FF3B30) band of the red width just outside its edges, then a white band of the white width outside the red. Both bands are clipped to the picture, and nothing is drawn inside the mark.
  5. Write it as `importPicture` does, at the same pixel size.

### The mock

- **`make-fixtures`** writes `web/test/fixtures/picture.json`: `{"version": 1, "width": 390, "height": 844, "content": "<base64 PNG>"}`. It holds a phone screen from `drawnScreen(header:button:)` in colors of its own, which fits the cap unscaled.
- **`bridge.js` mock:**
  - `importPicture` and `choosePicture` reply with that picture as `{path: '/mock/screenshots/picture-<n>.png', width, height, content}`, whatever was dropped. `<n>` counts the mock's pictures.
  - `markPicture` replies `{path: '/mock/screenshots/marked-<n>.png'}` for a path it gave, else `pictureGone`.
  - Every path it gives joins `heres.screenshots.taken`, so `copyScreenshots` and `discardScreenshots` treat them as screenshots.
  - `?pictureError` makes `importPicture` and `choosePicture` fail with `pictureUnreadable` and its message.
  - A missing or malformed `picture.json` fails with `invalidFixtures`, naming the file, as the notes loader does.

### `CLAUDE.md`

Approved with the plan:

- **Architecture's Heres line,** after the screenshots: "the pictures the user adds to comments, from a dropped or pasted file's bytes or the Open panel, turned upright, scaled down and written as PNGs without their metadata to the screenshots folder, and a marked one's outlined copy".
- **The make-fixtures line** gains "and the mock picture".

## Verification

Tests first (`tdd` skill).

- **`swift test`:**
  - **`BridgeRequestTests`:**
    - each request decodes;
    - refusals: bad base64, empty content, content over the limit refused before decoding, an unknown key, a relative or non-PNG path, a mark breaking `PictureRect`'s rules;
    - `discardScreenshots` takes 400 paths and refuses 401; `copyScreenshots` takes 200 and refuses 201.
  - **`PicturesTests`,** on images the tests generate with Core Graphics and ImageIO:
    - `longSide` for the cases above, and never above the input's long side;
    - PNG, JPEG and HEIC each read and written as a PNG of the fitted size;
    - a JPEG with orientation 6 comes out turned: a 400 × 300 image gives 300 × 400;
    - a JPEG carrying GPS and Exif properties gives a PNG with neither;
    - text bytes give `pictureUnreadable`;
    - data over 20 MiB, and a PNG whose header says 10,000 × 6,000, give `pictureTooLarge`, the latter without decoding;
    - the file is `<UUID>.png` in a folder it creates;
    - `bandWidths` for long sides 100, 300, 600 and 1,200;
    - the outline: red at the band just outside a mark, white outside that, the mark's inside and the source file unchanged;
    - a mark touching the picture's edge clips that side's bands;
    - a mark past the edge gives `pictureFailed`.
- `swift run make-fixtures`: only `picture.json` is new, and the other fixtures don't change.
- **`node --test 'web/test/**/*.test.js'`,** with **`bridge.test.js`:**
  - the mock's numbered paths and the fixture's size and content;
  - `markPicture` on a given path and on an unknown one;
  - `?pictureError`;
  - the paths in `heres.screenshots.taken`.
- `scripts/build.sh debug`.

The requests' use by the page, and the Open panel, are checked in step 4's launch.

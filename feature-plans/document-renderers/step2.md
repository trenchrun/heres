# Step 2: PDFs in the app

## Goal

The app reads a PDF at a version with PDFKit and answers two bridge requests. `pdf` gives its pages' sizes, text and fingerprints, and `pdfPage` gives one page drawn as a PNG at a width. A new macOS-only target, `PDFPages`, does the reading and drawing, so the app's bridge and `make-fixtures` answer alike. `make-fixtures` records every PDF change's replies, and mock mode replays a page's drawing at any width. Nothing in the page asks for them yet.

## Files affected

| File | Change |
|---|---|
| `Package.swift` | Library target `PDFPages`, depending on `GitCore`; `Heres` and `make-fixtures` depend on it; test target `PDFPagesTests` |
| `Sources/PDFPages/PDFPages.swift` | New: a PDF's pages read, fingerprinted and drawn with PDFKit |
| `Sources/PDFPages/PDFReader.swift` | New: answers `pdf` and `pdfPage` through a `GitClient`, keeping recent PDFs' bytes |
| `Sources/GitCore/GitClient.swift` | `fileContent(at:path:)` and `FileContent` |
| `Sources/GitCore/BridgeRequest.swift` | Decodes `pdf` and `pdfPage` |
| `Sources/Heres/Bridge.swift` | Answers them through its `PDFReader` |
| `Sources/make-fixtures/main.swift` | `FileKind` gains `pdf`, which records both requests; the recorder answers them |
| `Tests/PDFPagesTests/PDFPagesTests.swift` | New |
| `Tests/GitCoreTests/GitClientTests.swift` | `fileContent`'s cases |
| `Tests/GitCoreTests/BridgeRequestTests.swift` | Decoding and refusals |
| `web/js/bridge.js` | Mock mode answers `pdfPage` at any width with the recorded drawing |
| `web/test/bridge.test.js` | That |
| `web/test/fixtures/office.json` | Regenerated |
| `CLAUDE.md` | Architecture: `PDFPages`; `make-fixtures` records PDF replies; "Parsing lives in JS" gains PDFs' pages as an exception |

## Change surface

### `Package.swift`

- `.target(name: "PDFPages", dependencies: ["GitCore"])`, macOS-only, as `ProcessLookup` is. `GitCore` stays Foundation-only.
- `Heres` and `make-fixtures` gain `PDFPages`.
- `.testTarget(name: "PDFPagesTests", dependencies: ["PDFPages", "RepoBuilder"])`.

### `GitClient.fileContent`

```swift
/// A file's bytes at a version, as the `content` request reads them.
public enum FileContent: Sendable, Equatable {
    case present(Data), absent, notRegular, tooLarge(size: Int)
}
/// Reads a file's bytes at a commit, or in the working tree when `commit` is nil, with `content`'s commands and limit.
public func fileContent(at commit: CommitHash?, path: RepoPath) async throws(GitError) -> FileContent
```

- **At a commit:** `ls-tree` gives the entry, then `cat-file blob` the bytes, as `content` runs them.
  - No entry: `absent`.
  - A symlink, a submodule or any entry other than a regular blob: `notRegular`.
  - A blob over `contentLimit`: `tooLarge`, with its size.
- **In the working tree:** `workingFile(path, limit: contentLimit)`, which follows no symlink.
  - A missing file, a symlink or anything but a regular file: `absent`, as `content`'s empty `working` reads in the page.
  - A file over the limit: `tooLarge`.
- No git command is added.

### The two requests

`BridgeRequest` gains:

```swift
case pdf(at: CommitHash?, path: RepoPath), pdfPage(at: CommitHash?, path: RepoPath, page: Int, width: Int)
/// The most pages the PDF view reads, and a `pdfPage` request's highest page.
public static let pdfPagesLimit = 500
/// The widths in pixels a `pdfPage` request takes.
public static let pdfPageWidths = 100...2_400
```

Both reject unknown keys, and a field at fault throws `invalidRequest` naming it.

**`pdf`.** Params: `{ hash?: string, path: string }`, `hash` absent for the working tree. Reply data:

| `state` | Other fields |
|---|---|
| `pages` | `pages`: `[{ width, height, text, fingerprint }]`, in order: points with the rotation applied, the page's text, and 64 lowercase hex digits |
| `absent`, `notRegular` | — |
| `tooLarge` | `size`, in bytes |
| `unreadable`, `locked` | — |
| `tooManyPages` | `count` |

A working-tree read also carries `working`, the file's size line as `content` gives it, or `""` when absent. The page joins it to the section's reload key.

**`pdfPage`.** Params: `{ hash?: string, path: string, page: number, width: number }`. `page` is an integer from 1 to `pdfPagesLimit`, and `width` an integer in `pdfPageWidths`. Reply data:

| `state` | Other fields |
|---|---|
| `drawn` | `png`: the PNG in base64; `width`, `height`: its pixels |
| `absent`, `notRegular`, `tooLarge`, `unreadable`, `locked`, `tooManyPages` | as `pdf`'s |
| `noPage` | — the PDF has fewer pages |

A git failure is a failure reply, as `content`'s is.

### `PDFPages`

```swift
/// A page as the `pdf` request describes it.
public struct PDFPageSummary: Sendable, Equatable { public let width, height: Double; public let text, fingerprint: String }
public enum PDFReading: Sendable, Equatable { case pages([PDFPageSummary]), unreadable, locked, tooManyPages(Int) }
public enum PDFPageDrawing: Sendable, Equatable { case drawn(png: Data, width: Int, height: Int), unreadable, locked, tooManyPages(Int), noPage }

public enum PDFPages {
    @concurrent public static func read(_ bytes: Data) async -> PDFReading
    @concurrent public static func draw(_ bytes: Data, page: Int, width: Int) async -> PDFPageDrawing
}
```

The rules are the summary's **Reading a PDF**, rules 2 to 5:

- **States.**
  - Bytes PDFKit doesn't open, or a document without pages, are `unreadable`.
  - A document that `isLocked` is `locked`; no password is tried.
  - Over 500 pages is `tooManyPages`.
- **Pages.**
  - A page's size is its crop box in points, width and height swapped for a rotation of 90 or 270.
  - Its text is `PDFPage.string`, or `""`.
- **Fingerprint.**
  - The page is drawn as for `draw`, fitted within 512 × 512 pixels.
  - The bitmap is 8-bit RGBA in sRGB, premultiplied, on white.
  - The fingerprint is the SHA-256 of its bytes, from CryptoKit.
- **Drawing.**
  - The crop box, rotated, with annotations' appearances, on white, `width` pixels wide.
  - A drawing over 8 million pixels draws narrower, at the widest width that fits.
  - It's encoded as a PNG with ImageIO.
- **Isolation.** Each call opens its own `PDFDocument`, and no PDFKit object outlives the call.

### `PDFReader`

```swift
/// Answers a page's `pdf` and `pdfPage` requests through its client, keeping the bytes of the last four PDFs read at a commit.
public actor PDFReader {
    public init(client: GitClient)
    public func reply(to request: BridgeRequest) async -> BridgeReply
}

let reply = await pdfs.reply(to: request)
```

- **Bytes** come from `client.fileContent`. Its `absent`, `notRegular` and `tooLarge` become the reply's states without PDFKit.
- **Kept bytes.**
  - The bytes of the last four PDFs read at a commit are kept, by commit and path, the oldest dropped first.
  - A working file is read on every request.
- **Tests.** An internal initializer takes the loading function in place of the client, so tests count reads.
- **Other requests.** Called with any request but `pdf` or `pdfPage`, it returns `invalidRequest`.
- **The bridge.** `Bridge` holds one reader for its worktree page's client.

### `make-fixtures`

- **`FileKind.pdf`** (`pdf`) reads `pages`. For each side of a PDF change, the recorder records `pdf`. For each page of a `pages` reply, it records `pdfPage` at width 600. This applies to commits, uncommitted changes and untracked files alike.
- **The recorder** answers `.pdf` and `.pdfPage` through a `PDFReader` on its client.

### Mock mode

`bridge.js` answers a `pdfPage` request with the reply recorded at width 600 for the same `hash`, `path` and `page`, whatever width it asks. The image then scales to its place.

### `CLAUDE.md`

- **Architecture** gains, after `Sources/ProcessLookup`: "`Sources/PDFPages`: the macOS-only reading of a PDF with PDFKit, for the `pdf` and `pdfPage` requests: each page's size, text and fingerprint, and a page drawn as a PNG, from the file's bytes read through GitCore. The app's bridge and `make-fixtures` answer through it."
- **`Sources/make-fixtures`** records "GitCore's command outputs and the PDF replies".
- **"Parsing lives in JS"** gains: "…and PDFs' pages, which `PDFPages` reads and draws with PDFKit."

## Verification

- **`swift test --filter PDFPagesTests`,** on PDFs from `PDFWriter`:
  - **Reading:**
    - the brochure's, the claim form's and the flyer's page counts, sizes in points (US Letter, A4, A5), and the rotated page's swapped size;
    - each page's text read back.
  - **Fingerprints:**
    - equal for the same page across two reads, and across two titles;
    - different for the recolored band.
  - **States:**
    - bytes that aren't a PDF, and `scans/damaged.pdf`'s bytes: `unreadable`;
    - a document PDFKit writes with a user password: `locked`;
    - 501 pages: `tooManyPages(501)`.
  - **Drawing:**
    - a PNG that ImageIO decodes, at the width asked, with the page's proportions;
    - the rotated page drawn landscape;
    - a 100 × 20,000-point page at 2400 pixels drawn narrower, at most 8 million pixels;
    - `noPage` past the last page.
  - **`PDFReader`,** on a `RepoBuilder` repository:
    - `pdf` at a commit and in the working tree, with `working` for the latter;
    - an absent path; a symlink (`notRegular`);
    - a file over 10 MiB (`tooLarge` with its size);
    - `pdfPage` drawn, and `noPage`;
    - kept bytes:
      - a fifth commit PDF drops the first, which is then read again;
      - a working file is read on every request.
- **`swift test --filter GitClientTests`:** `fileContent` present with exact bytes, absent, a symlink and a submodule entry, and over the limit, at a commit and in the working tree.
- **`swift test --filter BridgeRequestTests`:**
  - both requests with and without `hash`;
  - refusals of an unknown key;
  - refusals of `page` 0, 501 and 1.5;
  - refusals of `width` 99, 2401 and 600.5.
- **`swift test`,** every suite.
- **`swift run make-fixtures`:**
  - `office.json` gains the `pdf` and `pdfPage` replies;
  - it stays under 1 MB;
  - it is the same when run twice;
  - the other fixtures don't change.
- **`node --test web/test/bridge.test.js`:** a mock `pdfPage` at width 1400 replays the drawing recorded at 600; an unrecorded page rejects with `notRecorded`.
- **`scripts/build.sh debug`** builds the app with `PDFPages` linked.

## Left to later steps

The PDF model, which reads these replies: step 6. The PDF view, which asks for them: step 8.

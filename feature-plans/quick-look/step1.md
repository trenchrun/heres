# Step 1: pictures in the app

## Goal

The app answers `filePreview` with macOS's picture of a file at a commit or in the working tree. It reads a temporary copy, and deletes it once drawn. No page asks for it yet.

## Files affected

| File | Change |
|---|---|
| `Sources/GitCore/GitClient.swift` | `copyFile`, which writes a version of a file outside the repository |
| `Sources/GitCore/BridgeRequest.swift` | The `filePreview` request and the size limit |
| `Package.swift` | The `FilePreviews` target, for the app and `make-fixtures`, and `FilePreviewsTests` |
| `Sources/FilePreviews/PreviewCopies.swift` | New: the temporary copies |
| `Sources/FilePreviews/FilePictures.swift` | New: draws a file's picture with QuickLookThumbnailing |
| `Sources/FilePreviews/FilePreviewReader.swift` | New: answers `filePreview` |
| `Sources/Heres/Bridge.swift` | Answers through the reader |
| `Sources/Heres/AppDelegate.swift` | Deletes the copies' folder when Heres quits |
| `Sources/make-fixtures/main.swift` | The recorder answers `filePreview` through the reader |
| `Tests/GitCoreTests/GitClientTests.swift`, `BridgeRequestTests.swift` | `copyFile` and decoding |
| `Tests/FilePreviewsTests/FilePreviewsTests.swift` | New: the copies and the reader |
| `CLAUDE.md` | The target, `copyFile`, and the exception to "Parsing lives in JS" |

## Change surface

### `GitClient`

```swift
/// What `copyFile` did with a file's version.
public enum FileCopy: Sendable, Equatable { case copied(size: Int), absent, notRegular, tooLarge(size: Int) }

/// Writes a file's bytes at a commit, or a copy of the working file when `commit` is nil, to `file`, whose folder exists.
public func copyFile(at commit: CommitHash?, path: RepoPath, limit: Int, to file: URL) async throws(GitError) -> FileCopy

let copied = try await client.copyFile(at: hash, path: path, limit: BridgeRequest.previewFileLimit, to: copy)
```

- **At a commit:** the entry comes from `ls-tree -l`, as `fileContent` reads it, within `withoutLazyFetch`. The bytes are `cat-file blob`'s stdout, written straight to the file.
- **The working file:** the checks of `workingSize`, then a file copy. A missing file, a link, or a file reached through one is `absent`, as in `fileContent`.
- **Nothing is written** for `absent`, `notRegular` and `tooLarge`. A failed write throws, and the caller deletes the copy's folder.

### The request

| Request | Params | Decoded as |
|---|---|---|
| `filePreview` | `{hash?, path}`, no other keys | `.filePreview(at: CommitHash?, path: RepoPath)` |

`BridgeRequest.previewFileLimit` is 100 MiB.

### `FilePreviews`

A macOS-only target that depends on `GitCore`.

```swift
/// The temporary copies of files macOS previews, each in a folder of its own under one folder per process.
public struct PreviewCopies: Sendable {
    public init(folder: URL)
    /// `heres-previews-<process id>` in the user's temporary folder.
    public static var processFolder: URL { get }
    /// Makes a new folder and returns the address in it of a file named `name`, which doesn't exist yet.
    public func make(name: String) throws -> URL
    /// Deletes a copy with its folder; a missing one is fine.
    public func delete(_ copy: URL)
    /// Deletes every copy; a missing folder is fine.
    public func deleteAll() throws
}
```

```swift
/// A file's picture as a PNG, or why there is none.
public enum FilePicture: Sendable, Equatable { case drawn(png: Data, width: Int, height: Int), noPicture, tookTooLong }

public enum FilePictures {
    /// The box in pixels a picture fits in.
    public static let side = 1_600
    /// Draws macOS's thumbnail of a file, never its icon, within `side` × `side` pixels, giving up after `timeout`.
    public static func draw(_ file: URL, side: Int = side, timeout: Duration = .seconds(20)) async -> FilePicture
}
```

```swift
/// Answers a page's `filePreview` requests through its client.
public actor FilePreviewReader {
    public init(client: GitClient, copies: PreviewCopies, side: Int = FilePictures.side)
    /// Draws with `draw`, as `FilePictures.draw` does.
    init(client: GitClient, copies: PreviewCopies, draw: @escaping @Sendable (URL) async -> FilePicture)
    /// The reply to a `filePreview` request; `invalidRequest` for any other.
    public func reply(to request: BridgeRequest) async -> BridgeReply
}

let reader = FilePreviewReader(client: client, copies: PreviewCopies(folder: PreviewCopies.processFolder))
```

- **Drawing** follows [the summary's rules](summary.md#drawing-a-picture). The request asks for `.thumbnail` only, at scale 1. The generator, its request and the timer stay on one actor, so cancelling needs no unsafe annotation.
- **Errors.** A cancelled request is `tookTooLong`. Any other generator error is `noPicture`.
- **The copy's name** is the path's last component. The copy is deleted before the reply, whatever the outcome.

### The reply

| `state` | Other fields |
|---|---|
| `drawn` | `png` in base64, `width`, `height`, `size` |
| `noPicture`, `tookTooLong`, `tooLarge` | `size` |
| `absent`, `notRegular` | — |

- `size` is the file's size in bytes.
- For the working file, the reply also has `working`: the size and a newline, or an empty string when absent, as `pdf` gives it.
- A copy that can't be written fails with `gitFailed` and its message. A partial clone without the file fails with `contentsNotDownloaded`.

### `CLAUDE.md`

- **Architecture:**
  - the GitCore line gains copying a file's version to a temporary file;
  - a new line describes `Sources/FilePreviews`;
  - `make-fixtures` records its replies.
- **"Parsing lives in JS":** `FilePreviews`, which has macOS draw files' pictures, joins `PDFPages` as an exception.

## Verification

- `swift test --filter GitClientTests`, on a temporary repository:
  - a file at a commit and the working file copy byte for byte, NUL bytes and a non-ASCII name included;
  - a missing path, a symlink and a submodule give their states and write nothing;
  - a file over a small `limit` is `tooLarge` with its size, at a commit and in the working tree;
  - the index file is unchanged after both.
- `swift test --filter BridgeRequestTests`: decoding with and without `hash`; refusals for a bad hash, a bad path and an unknown key.
- `swift test --filter FilePreviewsTests`, with a stand-in for `draw`:
  - each state's reply, with and without `working`;
  - the stand-in sees a file with the path's own name and bytes, and the copies' folder is empty after each reply, failures included;
  - `delete` and `deleteAll` accept what's already gone.
- No test calls macOS's drawing. Step 2 runs it.
- `scripts/build.sh debug` without new warnings.

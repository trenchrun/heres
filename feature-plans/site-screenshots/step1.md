# Step 1: Keeping pictures

## Goal

GitCore keeps pictures of a version's pages in Application Support, finds them by the version's files, and lists a version's page files. The page can read both.

## Files affected

| File | Change |
|---|---|
| `Sources/GitCore/SitePictures.swift` | New: the store |
| `Sources/GitCore/GitCommand.swift` | The tree lookup and the recursive listing |
| `Sources/GitCore/GitRequest.swift` | `siteFiles` |
| `Sources/GitCore/GitClient.swift` | Runs `siteFiles`; reads a version's tree |
| `Sources/GitCore/BridgeRequest.swift` | Decodes `sitePictures` and `siteFiles` |
| `Sources/GitCore/BridgeReply.swift` | The `sitePictures` reply |
| `Sources/Heres/Bridge.swift` | Answers `sitePictures` |
| `Sources/Heres/VersionKeeper.swift` | Deletes or moves a history's pictures |
| `Sources/Heres/AppDelegate.swift` | Passes the pictures' folder |
| `Tests/GitCoreTests/SitePicturesTests.swift` | New |
| `Tests/GitCoreTests/GitCommandTests.swift` | The two commands |
| `Tests/GitCoreTests/BridgeRequestTests.swift` | The two requests |
| `Tests/GitCoreTests/GitClientTests.swift` | The listing and the tree on a real repository |
| `Tests/AppTests/VersionKeeperTests.swift` | A history's pictures |

## Change surface

### The store

```swift
/// A page's picture: the version it was taken of, its address without a fragment, when, and the widths cut at the longest height.
public struct SitePicture: Sendable, Codable, Equatable {
    public let version: CommitHash
    public let address: String
    public let takenAt: Date
    public let cut: [Int]
}
```

```swift
/// The pictures of versions' pages, by repository and by the tree of the version's files.
public enum SitePictures {
    public static let widths = [1280, 390]
    public static func folder(besides stateFile: URL) -> URL
    public static func keep(_ picture: SitePicture, images: [Int: Data], tree: CommitHash, commonDir: String, in folder: URL) throws(GitError)
    public static func pictures(tree: CommitHash, commonDir: String, in folder: URL) throws(GitError) -> [SitePicture]
    public static func images(address: String, tree: CommitHash, commonDir: String, in folder: URL) throws(GitError) -> (SitePicture, [Int: Data])?
    public static func delete(commonDir: String, in folder: URL) throws(GitError)
    public static func move(from commonDir: String, to newCommonDir: String, in folder: URL) throws(GitError)
}
```

```swift
let kept = try SitePictures.pictures(tree: try await client.tree(of: commit), commonDir: client.repo.commonDir, in: folder)
```

- Files are laid out as in [Stored pictures](summary.md#stored-pictures). The repository id is the one `VersionNotes` uses.
- `keep` needs an image for each width. It writes the images, then the JSON atomically, and replaces a page's earlier picture. It then prunes the repository to 500 MB, by the JSON's modification time, never the picture just kept.
- `pictures` is sorted by address. A missing folder gives none. A page whose JSON is absent, malformed or names an address with another id is left out, as is one lacking an image.
- `images` is nil for a page without a complete picture.
- `move` does nothing without pictures, and replaces nothing at the new id.
- The store follows no symlinks.

### Git commands

| Command | Decisions | Output |
|---|---|---|
| `rev-parse --verify --end-of-options <hash>^{tree}` | Fails for an unknown version | the tree's id |
| `ls-tree -r -z --name-only --end-of-options <hash> -- <folders>` | Folders are literal paths; missing ones are ignored | paths, each ending in NUL |

`GitClient.tree(of:)` is internal to Swift; no request exposes it.

### Requests

| Request | Params | Reply |
|---|---|---|
| `sitePictures` | `{hash}` | `{pictures: [{address, takenAt, cut}]}`; `takenAt` in seconds, `cut` a list of widths |
| `siteFiles` | `{hash, folders}`: 1 to 4 paths as `entries` takes them | `{files}` |

Unknown keys are refused, as in `entries`.

### Histories

- `VersionKeeper` takes the pictures' folder.
- `deleteHistory` deletes the history's pictures once the history is gone. `startTracking` moves them to the new repository's id.
- A failure is logged and doesn't fail the action.

## Verification

- `swift test`:
  - the store: keep and read back; a JSON or an image missing; another address behind an id; a page kept again; the cap removing the oldest and never the new one; delete; move, with and without pictures;
  - two commits with the same files find the same pictures;
  - commands: both build with `--end-of-options`, and run read-only as the boundary tests require;
  - the listing on a real repository: nested and non-ASCII paths, a missing folder;
  - requests: 0 and 5 folders, a path outside the repository, an invalid hash;
  - a deleted history loses its pictures; a tracked one's are found through the new repository.
- `scripts/build.sh debug`.

## Left for later

Nothing writes pictures until step 3.

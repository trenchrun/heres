# Step 1: Site files in GitCore

## Goal

GitCore serves a version's website files by address, as GitHub Pages resolves them, at a commit or in the working tree, reading without following symlinks. Two new reads tell the page where a version's site is and which of its files name others. The website set records both reads for mock mode.

## Files affected

| File | Change |
|---|---|
| `Sources/GitCore/Site.swift` | New: `SiteVersion`, `SiteLocation`, `SiteFile`, `GitClient.siteFile`, the content types |
| `Sources/GitCore/GitCommand.swift` | `grep` allowed; the `treeEntries` and `mentions` builders |
| `Sources/GitCore/GitRequest.swift` | The `entries` and `mentions` requests |
| `Sources/GitCore/GitClient.swift` | Runs both requests; the working-file read shared with `siteFile` |
| `Sources/GitCore/BridgeRequest.swift` | Decodes `entries` and `mentions` |
| `Tests/GitCoreTests/SiteTests.swift` | New: the origin's format, resolution and content types |
| `Tests/GitCoreTests/GitCommandTests.swift` | The two builders |
| `Tests/GitCoreTests/GitClientTests.swift` | Both requests on built repos |
| `Tests/GitCoreTests/BridgeRequestTests.swift` | Their decoding and refusals |
| `Sources/make-fixtures/main.swift` | The website set records `entries` and `mentions` |
| `web/test/fixtures/website.json` | Re-recorded |
| `docs/development.md` | The website set's site reads |
| `CLAUDE.md` | Architecture's GitCore line |

## Change surface

### The origin (`Site.swift`)

```swift
/// A version a website preview serves: a commit, or the working tree at a reload's generation.
public enum SiteVersion: Sendable, Hashable { case commit(CommitHash), workingTree(generation: Int) }

/// A version's site: the version and the folder holding it, nil for the top level; its host names both.
public struct SiteLocation: Sendable, Hashable {
    public static let scheme = "heres-site"
    public let version: SiteVersion
    public let root: RepoPath?
    public init(version: SiteVersion, root: RepoPath?)
    /// Parses a host; throws `invalidRequest` naming `url` for anything but the format below.
    public init(host: String) throws(GitError)
    public var host: String { get }
}
```

The host is `<version>.r<folder>`, all lowercase:

| Part | Format | Example |
|---|---|---|
| `<version>` | a commit's full hash (40 or 64 hex digits), or `w` and the generation in decimal, without leading zeros | `3f…e1`, `w0`, `w12` |
| `<folder>` | the folder's path as hex of its UTF-8 bytes; empty for the top level | `r` (top level), `r646f6373` (`docs`) |

`heres-site://3f…e1.r646f6373/plans.html` is `plans.html` in `docs` at commit `3f…e1`. Step 2's `previewURL` builds the same hosts. Both are tested on the same examples: the top level, `docs`, a folder with a space and an accented letter, a SHA-256 hash, `w0` and `w12`.

### Serving (`GitClient.siteFile`)

```swift
/// What an address serves in a version's site.
public enum SiteFile: Sendable, Equatable {
    case file(path: String, bytes: Data)
    /// A page that moved to the address with a trailing slash, its query kept.
    case redirect(to: String)
    /// Nothing at the address; the folder's 404.html when it has one within the limit.
    case notFound(page: Data?)
    case tooLarge(size: Int)
}

extension GitClient {
    /// The most bytes a served file has: 16 MiB, under the runner's 20 MiB output cap.
    public static let siteFileLimit: Int
    /// Serves an address, a percent-encoded path with an optional `?query`; throws `GitError` for git's failures.
    public func siteFile(_ location: SiteLocation, address: String) async throws(GitError) -> SiteFile
    /// The content type of a served file by its extension, ignoring case.
    public static func siteContentType(of path: String) -> String
}

let served = try await client.siteFile(location, address: "/about?tab=team")
```

**Resolution.** This is the decision:
1. The address's path is percent-decoded, and its query is kept only for a redirect. A path holding a `.` or `..` segment, NUL, a backslash, or an empty segment other than a trailing slash is `notFound`, and neither git nor the disk is read for it.
2. `/`, or a path ending in `/`, has one candidate: that folder's `index.html`.
3. Any other path `p` has three candidates, in order:
   1. `p` itself;
   2. `p.html`;
   3. `p/index.html`, which gives `redirect(to: p + "/" + query)`.
4. A candidate counts only as a regular file: mode `100644` or `100755` at a commit, and in the working tree a regular file reached through folders only (`GitClient.attributes(of:in:)`). A larger one gives `tooLarge`.
5. Without a candidate, the result is `notFound`, with the folder's `404.html` when it's a regular file within the limit.

**Reads:**
- **At a commit:** one `treeEntries` command of the candidates and `404.html`, all under the folder, then `cat-file blob` (the existing `blob` builder) of the one served.
- **In the working tree:** the same candidates are checked and read on disk. The generation isn't read.
- A missing object in a partial clone gives `contentsNotDownloaded`, as for other reads.

**Content types:**

| Extensions | Type |
|---|---|
| `html`, `htm` | `text/html; charset=utf-8` |
| `css` | `text/css; charset=utf-8` |
| `js`, `mjs` | `text/javascript; charset=utf-8` |
| `json`, `map` | `application/json; charset=utf-8` |
| `webmanifest` | `application/manifest+json` |
| `xml` | `application/xml` |
| `txt` | `text/plain; charset=utf-8` |
| `svg` | `image/svg+xml` |
| `png`, `jpg`, `jpeg`, `gif`, `webp`, `avif`, `bmp`, `ico` | `image/png`, `image/jpeg` (both), `image/gif`, `image/webp`, `image/avif`, `image/bmp`, `image/x-icon` |
| `woff`, `woff2`, `ttf`, `otf` | `font/woff`, `font/woff2`, `font/ttf`, `font/otf` |
| `mp4`, `webm`, `mp3`, `wav`, `ogg` | `video/mp4`, `video/webm`, `audio/mpeg`, `audio/wav`, `audio/ogg` |
| `pdf`, `wasm` | `application/pdf`, `application/wasm` |
| anything else | `application/octet-stream` |

### Commands (`GitCommand`)

`Subcommand` gains `grep`.

```swift
/// Prints each path's entry at a commit that exists, as mode, type, object id and size, a tab and the path, each ending in NUL.
public static func treeEntries(_ commit: CommitHash, paths: [RepoPath]) -> GitCommand
/// Lists the files under a folder, at a commit or in the working tree with untracked files, that contain any of the names, each ending in NUL.
public static func mentions(at commit: CommitHash?, root: RepoPath?, names: [String]) -> GitCommand
```

- **`treeEntries`:** `ls-tree -z --format=%(objectmode) %(objecttype) %(objectname) %(objectsize)%x09%(path) --end-of-options <commit> -- <paths>`.
  - A path that doesn't exist prints nothing.
  - Given `about` and `about/index.html`, only the second prints.
  - `treeEntry`, which `content` uses, stays as it is.
- **`mentions`:** `grep -l -z -I -F --no-color --no-line-number --no-column [--untracked] -e <name>… [<commit>] -- [<root>]`, with exit codes 0 and 1.
  - `--untracked` is given only without a commit. The names are fixed strings.
  - At a commit, each line is `<commit>:<path>` and NUL. In the working tree, it's `<path>` and NUL.
  - Nothing prints when no file matches.
  - The two `--no-` flags override `grep.lineNumber` and `grep.column`.

### Requests (`GitRequest`, `BridgeRequest`)

| Kind | Params | Reply outputs |
|---|---|---|
| `entries` | `hash` (optional; absent for the working tree), `paths`: 1 to 8 repository paths | At a commit, `entries`: `treeEntries`' raw output. In the working tree, `working`: `<size>`, a tab and the path, ending in NUL, for each path that is a regular file reached through folders only |
| `mentions` | `hash` (optional), `root` (optional; absent for the top level), `names`: 1 to 100 names | `files`: `mentions`' raw output |

- A name isn't empty, has at most 255 UTF-8 bytes, and holds no NUL, newline or `/`.
- Refusals name the field: `paths` or `names` with too few or too many items, or a bad item.

```swift
case "mentions": return .git(.mentions(at: hash, root: root, names: try params.names("names")))
```

### Recording (`make-fixtures`)

`recordWebsite` also records the site reads that step 2's model asks for:
- for each commit, `entries` at the commit of `index.html`, `docs/index.html`, `public/index.html` and `site/index.html`;
- for each parent the commit's changes are recorded against, the `mentions` calls of the summary's rule:
  - the first names: the base names of the changed files that aren't `.html` or `.htm`, old and new, sorted by UTF-16 code units and deduplicated;
  - the second names: from the first call's files, the base names of those that aren't pages and weren't searched, sorted the same way;
  - each call only when its list isn't empty;
- the same for the uncommitted changes, without `hash`.

The site is at the top level in this set. Ranges aren't recorded.

### `CLAUDE.md`

GitCore's line gains: "serves a version's website files by address for the preview, and lists the files that name others".

## Verification

- `swift test --filter SiteTests`:
  - **Hosts:** each example in the table built and parsed back. Refused: an uppercase hash, a short hash, `w01`, `w-1`, a folder that isn't hex or decodes to an invalid path, a missing `.r`, and extra parts.
  - **At a commit**, on a built repo:
    - `/` serves `index.html`, and `/about/` serves `about/index.html`;
    - `/about` redirects to `/about/`, keeping `?x=1`;
    - `/plans` serves `plans.html`, and `/plans.html` serves it exactly;
    - `/caf%C3%A9.html` serves `café.html`;
    - `/styles.css` serves its exact bytes;
    - a missing path serves `404.html`, or `notFound(page: nil)` without one;
    - a symlink and a submodule entry aren't served;
    - a file over the limit is `tooLarge`;
    - with `docs` as the folder, `/` serves `docs/index.html`;
    - `..`, `.`, `//` and NUL paths are `notFound` without running git.
  - **In the working tree:** the same cases. Also an untracked page served, a file reached through a symlinked folder refused, and an ignored file served.
  - **Content types:** each row of the table, uppercase extensions included, and an unknown one.
- `swift test --filter GitCommandTests`: both builders' arguments and exit codes, with and without a commit and a folder.
- `swift test --filter GitClientTests`:
  - `entries` at a commit and in the working tree, with present and absent paths, a folder and a symlink;
  - `mentions` at a commit and with `--untracked`, under a folder, with no match, and with `grep.lineNumber=true` set in the built repo's config.
- `swift test --filter BridgeRequestTests`: decoding both kinds, and each refusal.
- `swift run make-fixtures`: only `website.json` changes, gaining the new requests.
- `node --test 'web/test/**/*.test.js'`: unchanged results.

## Left to later steps

Parsing these replies and the model that asks for them: step 2. Serving through a scheme handler: step 4.

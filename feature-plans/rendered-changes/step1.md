# Step 1: GitCore's reads and the `book` fixture set

## Goal

GitCore reads a file's content at a commit or in the working tree, as bytes the page receives in base64, and the diff requests can ask for the whole file as context. A third scripted repo, a writer's short book, is recorded as the `book` fixture set with these reads and a note set, so the renderers' steps can be tested on recordings and reviewed in mock mode.

## Files affected

| File | Change |
|---|---|
| `Sources/GitCore/GitCommand.swift` | `ls-tree` among the allowed subcommands; the `treeEntry` and `blob` reads; whole-file context on `fileDiff` and `uncommittedFileDiff` |
| `Sources/GitCore/GitRunner.swift` | A run that returns stdout's bytes |
| `Sources/GitCore/GitRequest.swift` | The `content` request and `DiffContext` |
| `Sources/GitCore/GitClient.swift` | Answers `content`; passes the context to both diff commands |
| `Sources/GitCore/BridgeRequest.swift` | Decodes `content`, and `full` on `fileDiff` and `uncommittedDiff` |
| `Tests/GitCoreTests/GitCommandTests.swift` | The new builders' arguments; the new reads among the read-only commands |
| `Tests/GitCoreTests/GitClientTests.swift` | `content` and whole-file patches on temporary repos |
| `Tests/GitCoreTests/BridgeRequestTests.swift` | The decoding and refusals named below |
| `Sources/RepoBuilder/BookRepo.swift` | New: the scripted book repo |
| `Sources/make-fixtures/main.swift` | Records the new reads in every set; records the `book` set and writes its note set |
| `web/test/fixtures/*.json` | `book.json` and `book-notes.json` new; `scripted.json`, `scripted-edited.json` and `website.json` re-recorded with the new reads |
| `web/js/bridge.js` | `content` among the working-tree kinds that `?agent`'s edited recording replays |
| `docs/development.md` | The `book` set |
| `CLAUDE.md` | Architecture: GitCore reads a file's content at a commit and a working file's content |

## Change surface

### Commands the code runs

```text
git ls-tree -z --format=%(objectmode) %(objecttype) %(objectname) %(objectsize) --end-of-options <hash> -- <path>
git cat-file blob <object id>
```

- `ls-tree` prints one NUL-terminated record for the path, or nothing when the commit doesn't have it. A folder prints its tree with size `-`, and a submodule its commit. `--literal-pathspecs`, among the global options, keeps the path literal.
- `cat-file blob` prints the blob's bytes, and runs only for a blob of mode `100644` or `100755` whose size is within the limit.
- Both are reads. `GitCommand.Subcommand` gains `lsTree = "ls-tree"`.
- In a partial clone, a blob that isn't there fails as the other reads do: transports are disallowed, so the reply is `contentsNotDownloaded`.

```text
git diff … -U1000000 …        (fileDiff with whole-file context)
git diff-index -p … -U1000000 …   (uncommittedFileDiff with whole-file context)
```

- `-U1000000` takes the place of `-U3`, and nothing else changes. A file under a million lines then has one hunk holding all of it. `GitCommand.wholeFileContext` holds the number.
- `untrackedFileDiff` is unchanged, since an added file's patch already holds all of it.

### `GitRunner`

```swift
/// Runs a read like `run`, returning stdout's bytes undecoded.
public func runBytes(_ command: GitCommand, in directory: URL) async throws(GitError) -> Data
```

It has the same timeout, output limit, exit-code checks and errors as `run`.

### `GitRequest`

```swift
/// How much of a file a patch holds around its changes.
public enum DiffContext: Sendable, Hashable { case hunks, wholeFile }

case fileDiff(commit: CommitHash, parent: Parent, path: RepoPath, oldPath: RepoPath?, context: DiffContext)
case uncommittedDiff(parent: Parent, path: RepoPath, oldPath: RepoPath?, context: DiffContext)
/// A file's bytes at a commit, or in the working tree when `at` is nil.
case content(at: CommitHash?, path: RepoPath)
```

### The `content` reply (an interface between components)

| Request | Outputs |
|---|---|
| At a commit | `entry`: `ls-tree`'s raw output, or `""`. `content`: the blob's bytes in base64, or `""` when the entry is absent, isn't a regular file's blob, or is over the limit |
| In the working tree | `working`: `"<size>\n"`, or `""` when the path is absent, isn't a regular file, or is reached through a symlink. `content`: the file's bytes in base64, or `""` when `working` is empty or the size is over the limit |

- The limit is `GitClient.contentLimit`, 10 MiB. Base64 of 10 MiB fits in the runner's 20 MiB output limit.
- The working file is read as `working(_:)` reads it, through `GitClient.attributes(of:in:)`, without following symlinks.
- **Errors:**
  - An `ls-tree` record that isn't four space-separated fields ending in NUL fails, naming what was expected: `Unexpected output from git ls-tree: …`.
  - A read failure of the working file fails as `working(_:)`'s do.

### Bridge requests

| Kind | Params | Refusals (field named) |
|---|---|---|
| `content` | `hash` optional, a commit hash as `fileDiff`'s `hash`; `path` | `hash`, `path` as the other requests refuse them |
| `fileDiff` | as today, plus `full` optional, `true` for `DiffContext.wholeFile` | `full` when present and not a boolean |
| `uncommittedDiff` | as today, plus `full` as above | as above |

The page sends them as:

```js
bridge.request('content', { hash: commit.parents[0], path: 'images/cover.png' });
bridge.request('fileDiff', { hash, parent, path: 'chapters/01-arrival.md', full: true });
```

### `BookRepo` (its subjects are its contract, as `WebsiteRepo`'s are)

`user.email` is `you@example.com`. Two identities: You, `Mira Okafor <you@example.com>`, and Claude, an author You with the trailer `Co-Authored-By: Claude Sonnet 5 <noreply@anthropic.com>`. One branch, `main`, with no remote or worktrees.

| # | Subject | By | What changes |
|---|---|---|---|
| 1 | Start the book | You | Adds `chapters/01-arrival.md` (a title, six paragraphs, emphasis, a three-item list, a block quote), `notes.txt` (three plain paragraphs with line breaks), `images/cover.png` (48×64, blue with a white stripe), `images/sketch.jpg` (32×32), `images/map.svg` (a coastline path and a red marker), `fonts/serif.woff2` (200 bytes that aren't text) and `build.js` (a few lines) |
| 2 | Tighten the opening chapter | Claude | In chapter 1: words changed in the second paragraph, the third paragraph rewrapped without word changes, the fifth removed, a new one after the sixth, a list item reworded, one word made bold in the fourth. In `notes.txt`: one line changed and a paragraph added |
| 3 | Add chapter two | Claude | Adds `chapters/02-the-harbour.md`: front matter, a title, paragraphs, a table (ship, arrives, berth), a fenced block, a two-level list, a task list, a link, a reference link, `![Map of the harbour](../images/map.svg)`, `![Gull](https://example.com/gull.jpg)`, an inline `<span>`, a thematic break |
| 4 | New cover and map | You | `images/cover.png` replaced (60×80, red with a transparent corner); `images/map.svg`'s marker moved and recoloured; `images/sketch.jpg` removed |
| 5 | Revise chapter two | Claude | In chapter 2: a table cell changed, a table row added, a task checked, a line of the fenced block changed, a nested list item added, a paragraph turned into a heading, one paragraph lightly edited and another rewritten entirely |
| 6 | Rename chapter two | You | `chapters/02-the-harbour.md` renamed to `chapters/02-harbour.md`, with one word changed |
| 7 | Add the appendix | Claude | Adds `appendix.md`: 120 short paragraphs, `Entry <n>: …` |
| 8 | Fix a date in the appendix | You | One word changed in entry 80 |
| 9 | Speed up the build script | You | `build.js` edited; `fonts/serif.woff2`'s bytes changed |

- **Uncommitted:** a paragraph of chapter 1 edited, a line of `notes.txt` changed, and an untracked `images/harbour.png` (40×30, green).
- The images are small byte constants in `BookRepo`, written with `RepoBuilder.write(_:bytes:)`.

### Recording (`make-fixtures`)

**In every set** (scripted, scripted-edited, website and book), so mock mode can show each file by its view once Product turns the views on:

- each Markdown and text change gets `fileDiff`, or `uncommittedDiff` for a tracked uncommitted change, with `full: true`, beside the one without it;
- each image and SVG change gets `content` for each side that exists:
  - the old side at the parent or base, with the old path;
  - the new side at the commit, or without `hash` for the working tree.

`make-fixtures` holds the kinds' extensions for this, with a comment naming `file-kinds.js` (step 3), which the page uses.

**The `book` set** records what `recordWebsite` records for a repository without a remote or worktrees: `repoInfo`, `refs`, `tracks`, `worktrees` (both), the log, each commit with its changes, and the uncommitted changes. For the images its chapters reference, it also records `content` at every commit for each image and SVG in the tree, and without `hash` for the working tree's.

### `book-notes.json`

A note set, version 1, titled "Chapter two's changes". Its notes are on commits found by subject:

| On | File and lines | Shows |
|---|---|---|
| Revise chapter two | the added table row, new side | a note under a table row |
| Revise chapter two | the rewritten paragraph, old side | a note under a removed block |
| New cover and map | `images/cover.png`, no lines | a note on an image |
| Fix a date in the appendix | entry 80's line, new side | a note inside a fold |
| Tighten the opening chapter | `notes.txt`, its changed line | a note in the reading view |
| the uncommitted changes | `chapters/01-arrival.md`, the edited paragraph | a note on the working tree |

## Verification

- `swift test --filter GitCommandTests`:
  - `treeEntry`'s and `blob`'s arguments;
  - `-U1000000` in place of `-U3` with whole-file context, and the hunks context unchanged;
  - the new reads among `readCommands()`, so `onlyTheActionCommandsWrite` covers them.
- `swift test --filter GitClientTests`, on temporary repos:
  - `content` at a commit gives exactly the bytes of a file with non-UTF-8 bytes;
  - a path the commit lacks gives empty `entry` and `content`;
  - a folder, a symlink and a submodule give their entry and no content;
  - a blob over the limit gives its entry and no content;
  - the working file's bytes and size;
  - a working path reached through a symlinked folder gives empty outputs;
  - a missing working file gives empty outputs;
  - `fileDiff` and `uncommittedDiff` with whole-file context give one hunk starting at line 1 holding every line of a 50-line file with one change.
- `swift test --filter BridgeRequestTests`: `content` with and without `hash`; `full` on both diff kinds, absent meaning hunks; the refusals in the table.
- `swift run make-fixtures` writes `book.json` and `book-notes.json`. In the other sets, it only adds the new requests' entries: every entry recorded before is unchanged.
- `node --test` passes unchanged, since tests find recordings by their exact params.
- **Mock-mode review** of `?mock=book`: the history's nine versions, each version's changed files with their line diffs, and the images' binary state.

## Tests changed

| Test | Change | Reason |
|---|---|---|
| `GitCommandTests.swift` `readCommands()` | Adds `treeEntry`, `blob` and the whole-file builders | The read-only check covers every read |
| `BridgeRequestTests.swift` `fileDiff` and `uncommittedDiff` decoding | Expect `context: .hunks` without `full` | The cases gain a parameter |

## Left to later steps

Parsing the `content` reply and showing images: step 5. Asking for whole-file patches: step 4.

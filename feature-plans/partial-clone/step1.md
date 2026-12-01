# Step 1 — GitCore and bridge: blocked reads and the Download action

## Goal

Reads run with every transport disallowed, so they can't fetch from a partial clone's promisor remote, and a read blocked that way throws `contentsNotDownloaded`. The `commit` request stops needing file contents. A third user action, Download, fetches what one commit-and-parent comparison needs. The boundary rule in `CLAUDE.md` and the `tdd` skill name it.

## Files affected

| File | Change |
|---|---|
| `Sources/GitCore/GitRunner.swift` | a command that doesn't write runs with `GIT_ALLOW_PROTOCOL` set to the empty string |
| `Sources/GitCore/GitCommand.swift` | `writes` stored per command, `Subcommand.writes` removed; `commit` runs `log --no-walk`; new `downloadContents` builder; doc comments |
| `Sources/GitCore/GitRequest.swift` | `RepoAction.download(CommitHash, Parent)` |
| `Sources/GitCore/GitClient.swift` | `perform(.download)`; `run(_:)` maps a blocked lazy fetch to `contentsNotDownloaded` |
| `Sources/GitCore/GitError.swift` | `contentsNotDownloaded` |
| `Sources/GitCore/BridgeRequest.swift` | `download` kind |
| `Sources/GitCore/BridgeReply.swift` | the `contentsNotDownloaded` reply |
| `Sources/RepoBuilder/RepoBuilder.swift` | an initializer for partial clones |
| `Tests/GitCoreTests/GitRunnerTests.swift` | the environment of reading and writing commands |
| `Tests/GitCoreTests/GitCommandTests.swift` | `commit` and `downloadContents` arguments, which builders write, timeouts, exit codes |
| `Tests/GitCoreTests/BridgeRequestTests.swift` | decoding `download` |
| `Tests/GitCoreTests/BridgeReplyTests.swift` | the `contentsNotDownloaded` reply |
| `Tests/GitCoreTests/GitRemoteTests.swift` | integration on blobless and treeless clones |
| `CLAUDE.md` | GitCore line and boundary rules (see below) |
| `.claude/skills/tdd/SKILL.md` | the boundary item |

## Change surface

### Git commands

Both allow exit code 0 only.

| Builder | Command after the global options | Output |
|---|---|---|
| `commit(_:)` | `log --no-walk --format=<unchanged> --end-of-options <hash> --` | Unchanged and byte-identical to today's `show -s`. The output key stays `show`, so the parser and fixtures don't change |
| `downloadContents(_:parent:emptyTree:)` | `-c maintenance.auto=false diff-tree` followed by exactly the `changes` arguments for the same commit and parent | Discarded |

`-c maintenance.auto=false` goes after the global options and before the subcommand, as in `fastForward`. git passes it on to the `git fetch` child it starts for a lazy fetch, which otherwise may run `gc --auto`.

### GitCommand

```swift
/// True when the command writes to the repo; only the action builders return such commands.
public let writes: Bool

/// Writes: fetches what comparing a commit with a parent needs from a partial clone's promisor remote, without automatic maintenance.
public static func downloadContents(_ hash: CommitHash, parent: Parent, emptyTree: String) -> GitCommand
```

- `writes` is set by the builders. `Subcommand.writes` goes; the `Subcommand` doc no longer says which subcommands write.
- `downloadContents` has `writes == true` and `timeout == actionTimeout`.

### Runner

- `run(_:in:)` adds `GIT_ALLOW_PROTOCOL` with an empty value to the environment of a command whose `writes` is false. A writing command runs without it.
- Inherited `GIT_*` variables are still dropped first, so a `GIT_ALLOW_PROTOCOL` from the app's environment never reaches any command.

### Error and action

```swift
// GitError
/// A read needed objects a partial clone hasn't downloaded, and reads may not fetch them.
case contentsNotDownloaded

// GitRequest.swift
public enum RepoAction: Sendable, Hashable {
    case fetch, pull, download(CommitHash, Parent)
}
```

- `GitClient.run(_:)` throws `.contentsNotDownloaded` when one of the request's commands fails with exit code 128 and its stderr has a line matching `transport '<name>' not allowed`. Other failures are thrown as they are. `perform(_:)` and `resolveCommit(_:)` don't map: actions aren't blocked, and a user's own `protocol.allow` config can make Fetch print the same message.
- `perform(.download(hash, parent))` runs `downloadContents` with the client's empty tree.

```swift
try await client.perform(.download(hash, .commit(parentHash)))
```

### Bridge

| Kind | Params | Decodes to |
|---|---|---|
| `download` | `{ hash: string, parent: string }`, validated as for `changes`: `parent` is a hash or `"empty"` | `.action(.download(hash, parent))` |

The reply is `{ ok: true, data: {} }`, or the failure of the action. `Bridge.swift` needs no change: it already replies to every `.action`.

`BridgeReply(.contentsNotDownloaded)` is `{ ok: false, error: { code: "contentsNotDownloaded", message: "This partial clone doesn't have these files' contents yet; they need downloading from its remote." } }`.

### Test support

```swift
/// Clones a repo over file:// with a filter such as `blob:none`: a partial clone whose promisor remote is the source.
public convenience init(partiallyCloning source: RepoBuilder, filter: String) throws
```

- It sets `uploadpack.allowFilter=true` in the source first; without it the source ignores the filter and the clone is complete.
- The clone checks out `main`, so `main`'s blobs are local and older ones aren't.

### CLAUDE.md and the tdd skill

- **GitCore line** (`CLAUDE.md:26`): "read-only requests, and the user's Fetch, Pull and Download actions".
- **Requests only read** (`CLAUDE.md:37`) adds: they run with every transport disallowed (`GIT_ALLOW_PROTOCOL` empty), so a partial clone can't fetch missing objects for them.
- **The exceptions** (`CLAUDE.md:38`) become the three user actions, adding: Download fetches what a commit's comparison with a parent needs from a partial clone's promisor remote, writing only object packs.
- **tdd skill, boundary item** (`.claude/skills/tdd/SKILL.md:25`): each request kind builds only read-only subcommands and runs with transports disallowed, and only the Fetch, Pull and Download actions build writing commands.

## Verification

- `swift test --filter GitRunnerTests`: a read (`.refs`) sees `GIT_ALLOW_PROTOCOL=` with an empty value; a writing command (`.fetchAll`) doesn't see the variable; an inherited `GIT_ALLOW_PROTOCOL` reaches neither.
- `swift test --filter GitCommandTests`:
  - `commit` and `downloadContents` build the arguments above.
  - `writes` is true for exactly `fetchAll`, `fetchBranchRemote`, `fastForward` and `downloadContents`, and false for every read builder.
  - `downloadContents` has the action timeout and is added to `otherCommandsAllowOnlyExitZero`.
- `swift test --filter BridgeRequestTests`: `download` decodes with a hash parent and with `"empty"`; a missing or invalid `hash` or `parent` throws `invalidRequest` naming the field.
- `swift test --filter BridgeReplyTests`: the `contentsNotDownloaded` code and message.
- `swift test --filter GitRemoteTests`, on partial clones of a source whose history renames a file with an edit and modifies another:
  - In a blobless clone, `changes`, `fileDiff` and `blobs` for an older commit throw `contentsNotDownloaded`, and the clone's `.git` is unchanged (the suite's `snapshot` helper).
  - `commit` succeeds in blobless and treeless clones without changing `.git`.
  - After `perform(.download)`, `changes`, `fileDiff` and `blobs` for that pair succeed, the refs are unchanged, and there is no `FETCH_HEAD`.
  - The same for a root commit compared with the empty tree.
  - In a treeless clone, `changes` throws `contentsNotDownloaded`, and succeeds after `perform(.download)`.
  - With the promisor remote's URL pointing at a missing path, `perform(.download)` throws `.failed`, not `contentsNotDownloaded`.
  - `perform(.pull)` fast-forwards a blobless clone and updates its files.
- `swift test`: the whole suite, including `GitClientTests`' existing `commit` test, which pins the output format.
- `swift run make-fixtures`, then `git diff --exit-code web/test/fixtures`: no change.
- `node --test 'web/test/**/*.test.js'` still passes.

Left to step 2: the page's handling of `contentsNotDownloaded` and the Download button. Until then a partial clone's files pane shows the reply's message as an error.

# Step 1: GitCore reads of the uncommitted changes

## Goal

GitCore lists the uncommitted changes against HEAD and diffs each file, without ever writing or locking the index, and with Git LFS's filter off in diffs. The diff requests also return the working file's size and small content.

## Files affected

- `Sources/GitCore/GitCommand.swift`: the `status` and `diff-index` subcommands, four builders, the LFS filter override.
- `Sources/GitCore/GitRequest.swift`: three request cases.
- `Sources/GitCore/GitClient.swift`: runs them, reads the working file, reports an unreadable untracked file.
- `Sources/GitCore/Values.swift`: `RepoPath` rejects `.`, `..` and empty components.
- `Sources/GitCore/BridgeRequest.swift`: decodes the three kinds.
- `Sources/RepoBuilder/RepoBuilder.swift`: helpers for the change kinds the tests and step 2's scripted repo need.
- `Tests/GitCoreTests/GitCommandTests.swift`: argument lists, exit codes, none of the new builders writes.
- `Tests/GitCoreTests/GitClientTests.swift`: integration on temporary repos.
- `Tests/GitCoreTests/BridgeRequestTests.swift`: decoding and rejections.
- `Tests/GitCoreTests/ValuesTests.swift`: `RepoPath` components.
- `CLAUDE.md`: the GitCore line in Architecture, and the read-only rule (below).
- `.claude/skills/tdd/SKILL.md`: the read-only boundary item (below).

## Change surface

### Commands

`Subcommand` gains `status` and `diffIndex = "diff-index"`. Every new builder reads (`writes` false), so the runner disallows transports for it.

| Builder | Subcommand and the flags that are decisions | Output the parser relies on |
|---|---|---|
| `uncommittedStatus` | `status --porcelain=v2 -z --untracked-files=all --ignore-submodules=dirty --no-renames`. Filters as configured. | NUL-terminated records: `1 <XY> <sub> <mH> <mI> <mW> <hH> <hI> <path>`, `u <XY> <sub> <m1> <m2> <m3> <mW> <h1> <h2> <h3> <path>`, `? <path>`, with a trailing `/` for a repository inside the work tree |
| `uncommittedChanges(base:emptyTree:)` | `diff-index -r -z -M -C --raw --numstat --no-ext-diff --no-textconv --ignore-submodules=dirty --end-of-options <base> --`, with the LFS override | `changes`' format: raw entries with full ids (the new id is zeros when the file differs from the index), then numstat entries. A touched but unchanged file has a raw entry and no numstat entry |
| `uncommittedFileDiff(base:path:oldPath:emptyTree:)` | `diff-index -p --no-color --no-ext-diff --no-textconv -M -C --histogram -U3 --src-prefix=a/ --dst-prefix=b/ --ignore-submodules=dirty --end-of-options <base> -- [<oldPath>] <path>`, with the LFS override | One file's patch, as `fileDiff` prints it |
| `untrackedFileDiff(path:)` | `diff --no-index --no-color --no-ext-diff --no-textconv --histogram -U3 --src-prefix=a/ --dst-prefix=b/ -- /dev/null <path>`, with the LFS override. Allowed exit codes 0 and 1 | An added file's patch (`new file mode`, `--- /dev/null`); empty when git couldn't read the file |

- The LFS override is the config `-c filter.lfs.process= -c filter.lfs.clean= -c filter.lfs.required=false`, before the subcommand. git treats an empty filter command as no filter, and `required=false` keeps a user's `filter.lfs.required=true` from failing the read. `uncommittedStatus` doesn't get it, so that status's in-memory refresh of a touched LFS file compares cleaned content.
- `<base>` is the HEAD commit's hash, or the empty tree for `Parent.emptyTree`.
- Never `git diff` against the working tree: it rewrites `.git/index` even with `GIT_OPTIONAL_LOCKS=0`. `diff --no-index` uses no index.

```swift
/// Lists the paths that differ from HEAD in the index or the work tree, and the untracked ones, without renames or submodule contents.
public static let uncommittedStatus: GitCommand

/// Lists the files the work tree changes against a base, as `changes` lists a commit's, with Git LFS's filter off.
public static func uncommittedChanges(base: Parent, emptyTree: String) -> GitCommand

let command = GitCommand.uncommittedChanges(base: .commit(head), emptyTree: emptyTree)
```

### Requests

```swift
public enum GitRequest {
    // existing cases…
    case uncommitted
    case uncommittedDiff(parent: Parent, path: RepoPath, oldPath: RepoPath?)
    case untrackedDiff(RepoPath)
}
```

| Request | Outputs | Behaviour |
|---|---|---|
| `uncommitted` | `head`, `status`, `diffIndex` | Runs the existing `head` command first. An empty output means an unborn HEAD, compared with the empty tree; otherwise it must be one full hash and a newline, or it throws `failed` naming what was expected, as `resolveCommit` does. Then runs `uncommittedChanges` against that base, and `uncommittedStatus`. |
| `uncommittedDiff` | `diff`, `working` | `uncommittedFileDiff` against `parent`; `working` for `path`. |
| `untrackedDiff` | `diff`, `working` | `untrackedFileDiff`; `working` for the path. Exit 1 with empty output throws `failed(exitCode: 1, stderr:)` with the message "Git couldn't read `<path>` in the working tree; it may have been moved or deleted." |

`contentsNotDownloaded` mapping applies to these requests as to the others.

**`working` output**, read by `GitClient` from the file system without git:
- empty when the path doesn't exist, isn't a regular file (a symlink, a folder), or passes through a folder that is a symlink;
- otherwise the file's size in bytes in decimal and `\n`, followed by its content, decoded as UTF-8 with invalid bytes replaced, when the size is at most 1,024 bytes (the `blobs` request's small-blob limit).

It never reads outside the work tree: no symlink is followed, and `RepoPath` has no `.` or `..` component. Use only Foundation APIs that swift-corelibs-foundation also provides, as the rest of GitCore does.

### `RepoPath`

Also rejects a path with a `.`, `..` or empty component, such as `a/../b`, `./a`, `a//b` and `a/`, with a reason naming it. `.gitignore`, `..x` and `a/.b` stay valid. git never prints such paths, and the CLI's `repoPath` already normalises them.

### Bridge kinds

| Kind | Params | Request |
|---|---|---|
| `uncommitted` | none | `.git(.uncommitted)` |
| `uncommittedDiff` | `parent` (a hash or `"empty"`), `path`, `oldPath` optional | `.git(.uncommittedDiff(…))` |
| `untrackedDiff` | `path` | `.git(.untrackedDiff(…))` |

The replies are `BridgeReply.git`'s outputs, unchanged.

### RepoBuilder helpers

Each writes to its repo outside GitCore, as the existing helpers do:
- staging a move with `git mv`, and staging a deletion with `git rm`;
- moving a file's modification time without changing its content, so the file is stat-dirty;
- leaving a path unmerged as a conflicted merge would: index stages 1 to 3 (1 only when HEAD has the path) and a working file with conflict markers, through `git update-index --index-info`, without a merge or a new branch;
- creating a symlink;
- creating a repository in a folder inside the work tree.

### `CLAUDE.md` and the `tdd` skill

- **Architecture, GitCore line:** the read-only requests include the uncommitted changes' status and diffs, and reading a working file's size and small content.
- **Rules, under "Requests only read":** requests on the working tree never refresh or lock the index. `status` runs with `GIT_OPTIONAL_LOCKS=0`, and diffs use `diff-index` or `diff --no-index`, never `git diff` against the working tree. They run the repo's clean filters as git does, except Git LFS's filter, which is off in diffs. `status` keeps it, so git-lfs may store a changed file whose size didn't change in `.git/lfs/objects`.
- **`tdd` skill, boundary item 4:** add that requests on the working tree leave `.git/index` untouched, and that their diffs never run Git LFS's filter.

## Verification

`swift test`, tests first:

- **`GitCommandTests`:**
  - Each builder's full argument list.
  - The LFS override on the three diff builders and not on `uncommittedStatus`.
  - `--end-of-options` before the base, `--` before paths, and the empty tree for `.emptyTree`.
  - Exit codes 0 and 1 for `untrackedFileDiff` only.
  - The test pinning which builders write still lists only `fetchAll`, `fetchBranchRemote`, `fastForward` and `downloadContents`, with the new builders added as reads.
- **`ValuesTests`:** the rejected and accepted `RepoPath`s above.
- **`BridgeRequestTests`:** each kind decodes. Also rejected: a missing or non-string `path`, a bad `parent`, a `..` path; `oldPath` null counts as absent.
- **`GitClientTests`**, each on its own temporary repo:
  - `uncommitted` with an unstaged edit, an edit both staged and unstaged, a staged `git mv`, an unstaged and a staged deletion, a mode change, an untracked file in a new folder, a file ignored through `.git/info/exclude`, and a stat-dirty unchanged file:
    - `diffIndex` lists each tracked change once, the move as `R100` with both paths;
    - `status` lists the untracked file;
    - neither the ignored file nor the stat-dirty one is in `status`.
  - The index stays untouched: with a stat-dirty file present, running each of the three requests leaves `.git/index`'s bytes and modification date unchanged, and no `index.lock`.
  - Unborn HEAD: `head` is empty; `diffIndex` lists a staged file against the empty tree; `status` lists an untracked one.
  - A conflict made with the helper: `status` has a `u` record for it; `uncommittedDiff`'s patch holds the markers.
  - `uncommittedDiff` of a staged move with an edit: one patch with `rename from` and `rename to`.
  - `working`: the size and content for a small file, the size only past 1,024 bytes, and empty for a deleted file, a symlink and a path through a symlinked folder.
  - `untrackedDiff`: an added patch for a text file, `Binary files` for a file with a NUL byte, mode `120000` for a symlink, and the "couldn't read" error for a file deleted after it was listed.
  - LFS override. Set up a stand-in filter named `lfs` in the repo's config: its clean command changes the content and creates a marker file; set `filter.lfs.required=true` and `.gitattributes` `*.bin filter=lfs`; commit a `.bin`, then remove the marker. Then:
    - a stat-dirty unchanged `.bin` isn't in `status`, because status's filter makes the contents match;
    - after changing another `.bin`, running `uncommittedChanges`, `uncommittedFileDiff` and `untrackedFileDiff` directly through the runner succeeds and leaves no marker.

The web fixtures don't change in this step: no existing command changes, and step 2 records the new requests.

## Left to later steps

Parsing (step 2), the page (step 3), the app's watcher and handoff (step 4), the CLI (step 5).

# Step 1 — GitCore and bridge: tracking reads, Fetch and Pull

## Goal

GitCore and the bridge answer three new reads for the checked-out branch's tracking state and run the two user actions, Fetch and Pull. Read requests stay read-only, and tests pin that only the actions build writing commands. The scripted repo gains an upstream, and the fixtures are re-recorded. The read-only rule in `CLAUDE.md` is restated.

## Files affected

| File | Change |
|---|---|
| `Sources/GitCore/GitCommand.swift` | `remote`, `fetch` and `merge` subcommands; `writes`, `timeout`; builders for upstreams, remotes, ahead/behind, the two fetches and the fast-forward; doc comments say which commands write |
| `Sources/GitCore/GitRequest.swift` | `aheadBehind` request; `refs` gains two outputs; new `RepoAction` |
| `Sources/GitCore/GitClient.swift` | runs the new outputs and request; `perform(_:)` for actions |
| `Sources/GitCore/GitRunner.swift` | PATH with git's directory and Homebrew prefixes; a command's own timeout overrides the runner's |
| `Sources/GitCore/BridgeRequest.swift` | `aheadBehind`, `fetch` and `pull` kinds; `action` case |
| `Sources/gitview/Bridge.swift` | replies to `action` requests |
| `Sources/RepoBuilder/RepoBuilder.swift` | `config`, `deleteBranch`, and a cloning initializer for tests |
| `Sources/RepoBuilder/ScriptedRepo.swift` | an `origin` remote in config, with `main` tracking `origin/main` |
| `Sources/make-fixtures/main.swift` | refuses actions; records `aheadBehind` for the scripted repo and for HEAD's upstream in recorded real repos |
| `Tests/GitCoreTests/GitCommandTests.swift` | new builders' arguments, which builders write, timeouts, allowed exit codes |
| `Tests/GitCoreTests/GitRunnerTests.swift` | PATH and timeout override |
| `Tests/GitCoreTests/BridgeRequestTests.swift` | decoding of the three new kinds |
| `Tests/GitCoreTests/GitClientTests.swift` | the empty repo's `refs` reply includes the two new outputs |
| `Tests/GitCoreTests/GitRemoteTests.swift` | new: tracking reads and actions on a clone with a local remote |
| `web/test/fixtures/scripted.json` | re-recorded |
| `CLAUDE.md` | Project line, GitCore line and the Read-only rule restated (see below) |
| `.claude/skills/tdd/SKILL.md` | the boundary item names the actions |

## Change surface

### Git commands

All allow exit code 0 only. Revisions go after `--end-of-options`, as elsewhere.

| Builder | Command after the global options | Output the parsers rely on |
|---|---|---|
| `upstreams` | `for-each-ref --format=%(refname)%00%(upstream) refs/heads` | One line per local branch: its ref, NUL, its upstream ref or nothing |
| `remotes` | `remote` | One remote name per line. Names can't contain a newline, since git validates them as ref components |
| `aheadBehind(_ upstream: RefName)` | `rev-list --left-right --count --end-of-options HEAD...<upstream> --` | `<ahead>\t<behind>\n` |
| `fetchAll` | `fetch --all --prune --no-auto-maintenance --no-write-fetch-head --recurse-submodules=no --no-progress` | none |
| `fetchBranchRemote` | the same without `--all` | none |
| `fastForward` | `-c submodule.recurse=false merge --ff-only --no-autostash --no-stat --end-of-options @{upstream}`, the `-c` pair placed after the global options and before `merge` | none |

The flags are decisions recorded in `summary.md` (Approach 2), so none may be dropped. `--no-autostash` matters most: without it, a user's `merge.autoStash=true` stashes local edits and can leave conflicts.

### GitCommand

```swift
public enum Subcommand: String, Sendable {
    case revParse = "rev-parse", revList = "rev-list", forEachRef = "for-each-ref", log, show, diffTree = "diff-tree", diff
    case catFile = "cat-file", remote, fetch, merge
    /// True for `fetch` and `merge`, which only `RepoAction`s run.
    public var writes: Bool { get }
}

public let subcommand: Subcommand
/// True when the command writes to the repo; only the action builders return such commands.
public var writes: Bool { get }
/// Overrides the runner's timeout; set on the action commands only.
public let timeout: Duration?
public static let actionTimeout: Duration  // 300 s

public static let upstreams: GitCommand
public static let remotes: GitCommand
public static func aheadBehind(_ upstream: RefName) -> GitCommand
public static let fetchAll: GitCommand
public static let fetchBranchRemote: GitCommand
public static let fastForward: GitCommand
```

The type's doc comment changes from "One read-only git invocation" to say that the read builders run read-only commands, and only the action builders run writing ones.

### Requests and actions

```swift
public enum GitRequest: Sendable, Hashable {
    case refs, log(LogScope), commit(CommitHash), changes(CommitHash, Parent)
    case fileDiff(commit: CommitHash, parent: Parent, path: RepoPath, oldPath: RepoPath?)
    case blobs([CommitHash]), aheadBehind(RefName)
}

/// A user-started action that writes to the repo a `GitClient` is bound to.
public enum RepoAction: Sendable, Hashable { case fetch, pull }
```

- `refs` outputs: `forEachRef`, `head`, `upstreams`, `remotes`.
- `aheadBehind` outputs: `counts`.

```swift
/// Runs a user-started action: fetch updates every remote's tracking refs; pull fetches the branch's remote, then fast-forwards the branch.
public func perform(_ action: RepoAction) async throws(GitError)

try await client.perform(.pull)
```

- `.fetch` runs `fetchAll`.
- `.pull` runs `fetchBranchRemote`, then `fastForward`. A failed fetch throws, and the fast-forward doesn't run.
- Git's refusals (local changes, diverged, no upstream, a held lock) arrive as `GitError.failed` with git's stderr, as for every command.

### Runner

- **PATH.** Every command's PATH is git's own directory, then `/opt/homebrew/bin`, then `/usr/local/bin`, then the inherited `PATH`, with duplicates removed and the first occurrence kept. When the inherited environment has no `PATH`, launchd's default `/usr/bin:/bin:/usr/sbin:/sbin` follows the three. The init's signature doesn't change.
- **Timeout.** `run` uses `command.timeout`, falling back to the runner's own.

### Bridge

| Kind | Params | Decodes to | Reply data |
|---|---|---|---|
| `aheadBehind` | `{ upstream: "<full ref name>" }`, validated as `RefName`; errors name the field `upstream` | `.git(.aheadBehind(_))` | `{ counts }` |
| `fetch` | `{}` | `.action(.fetch)` | `{}` |
| `pull` | `{}` | `.action(.pull)` | `{}` |

```swift
case action(RepoAction)   // new BridgeRequest case
```

`Bridge` replies to `.action` with `.success([:])`, or with `BridgeReply(error)` for a thrown `GitError`.

### Test support and fixtures

```swift
public convenience init(cloning source: RepoBuilder) throws  // `git clone` of source: origin is source, main tracks origin/main
public func config(_ key: String, _ value: String) throws
public func deleteBranch(_ name: String) throws
```

- **ScriptedRepo.** Sets `remote.origin.url` (a path that never exists, such as `/fixtures/origin.git`), `remote.origin.fetch` `+refs/heads/*:refs/remotes/origin/*`, `branch.main.remote` `origin` and `branch.main.merge` `refs/heads/main`. The history and the subjects don't change. `main` is then 4 ahead of `origin/main` and 0 behind.
- **make-fixtures.**
  - `Recorder.record` throws for `.action`, saying actions write to the repo and aren't recorded.
  - `recordScripted` records `aheadBehind` for `refs/remotes/origin/main`.
  - `recordRepo` records `aheadBehind` for HEAD's branch's upstream when it has one and that ref exists. It reads the `upstreams` output and the `%(HEAD)` field, as `refNames` reads `forEachRef`.

### CLAUDE.md and the tdd skill

Approved with the plan.

- **Project line:** "a lightweight macOS viewer for Git history", without "read-only".
- **GitCore line:** "builds and runs the git commands: read-only requests, and the user's Fetch and Pull actions".
- **The Read-only rule** becomes "Never changes your work unasked" and says:
  - Requests only read: no command that writes, takes a lock or contacts a remote.
  - The exceptions are the two user actions:
    - Fetch: all remotes; it writes remote-tracking refs, tags and objects.
    - Pull: fetches the branch's remote, then a fast-forward-only merge of the checked-out branch that never autostashes.
  - They run only from a button or a menu command, never from refresh, focus, FSEvents, the CLI or `make-fixtures`.
  - The rest of the rule (only GitCore builds arguments, no shell, JS passes no arguments) stays.
- **tdd skill, boundary item:** each request kind builds only read-only subcommands, and only the Fetch and Pull actions build `fetch` and `merge`.

## Verification

Tests first (`tdd` skill). `swift test` must pass.

- **GitCommandTests**
  - Each new builder's exact arguments, including the `-c submodule.recurse=false` pair's position before `merge`, and the upstream after `--end-of-options` in `aheadBehind`.
  - `writes` is true for exactly `fetchAll`, `fetchBranchRemote` and `fastForward`, and false for every other builder.
  - The action builders carry `actionTimeout`; the others carry no timeout.
  - The new builders are added to `otherCommandsAllowOnlyExitZero`.
- **GitRunnerTests**, with the existing fake-git script pattern:
  - An `env` script shows PATH starting with the script's directory, `/opt/homebrew/bin` and `/usr/local/bin`, followed by the inherited entries without duplicates.
  - Without an inherited PATH, launchd's default follows the three.
  - A sleeper script that outlives the runner's 200 ms timeout still completes when run as `fetchAll`, whose own timeout applies.
- **BridgeRequestTests**
  - `aheadBehind` decodes a full ref.
  - A missing upstream and one outside `refs/heads/`, `refs/remotes/` or `refs/tags/` are rejected, naming `upstream`.
  - `fetch` and `pull` decode to their actions.
- **GitClientTests:** the empty repo's `refs` outputs now equal `forEachRef`, `head`, `upstreams` and `remotes`, all empty. The test is updated because the reply has more outputs; it is not loosened.
- **GitRemoteTests**, new. Each test builds a source repo and a clone with `RepoBuilder(cloning:)`, with a runner whose `HOME` is the clone's temporary directory, as `GitClientTests` does.
  - `refs` reports `main`'s upstream `refs/remotes/origin/main` and the remote `origin`.
  - `aheadBehind` counts commits on each side: `0\t2` after the source gains two commits and a fetch, and `1\t2` after one local commit.
  - Fetch brings in a new branch and a new tag, and prunes a branch deleted in the source. It writes no `FETCH_HEAD`.
  - Fetch with an extra remote that can't be reached throws git's error, and still updates `origin`'s refs.
  - Pull fast-forwards `main` and its files to the source's head. A staged change to a file the new commits don't touch is kept.
  - Pull with a local change to a file the new commits change throws an error containing "would be overwritten". HEAD and the file stay as they were.
  - Pull with `merge.autoStash=true` in the clone's config and the same local change throws, and leaves no `refs/stash`.
  - Pull on a diverged branch throws "Not possible to fast-forward" and leaves HEAD.
  - Pull on a branch without an upstream throws.
  - Pull succeeds when an extra remote can't be reached, since it fetches only the branch's remote.
  - Running every read request on the clone leaves its `.git` unchanged: the same paths, sizes and modification times before and after.
- **Fixtures.** `swift run make-fixtures` re-records `web/test/fixtures/scripted.json`. The diff adds only the `upstreams` and `remotes` outputs to `refs` replies and an `aheadBehind` entry with `4\t0\n`.
- **Web tests.** `node --test 'web/test/**/*.test.js'` still passes. The parsers ignore the new outputs until step 2.

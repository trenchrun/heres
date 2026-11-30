# Step 2 — GitCore: runner, repo resolution, typed read-only requests

## Goal

GitCore turns typed, validated requests into fixed read-only git commands, runs them with a timeout and an output cap, and returns their raw output. This is the app's whole read-only boundary.

## Files affected

- `Package.swift` — adds the `RepoBuilder` library (test support), used by `GitCoreTests` and, in step 3, `make-fixtures`.
- `Sources/GitCore/GitError.swift` — the error cases below (moved out of `GitLocator.swift`).
- `Sources/GitCore/Values.swift` — `CommitHash`, `RefName`, `RepoPath`, `Parent`, `LogScope`.
- `Sources/GitCore/GitRequest.swift` — the request enum and response type.
- `Sources/GitCore/GitCommand.swift` — the allowed subcommands, the global options, and building each request's commands.
- `Sources/GitCore/GitRunner.swift` — runs a command: environment, timeout, caps, exit codes.
- `Sources/GitCore/GitClient.swift` — opens a repo and runs requests in it.
- `Sources/RepoBuilder/RepoBuilder.swift` — builds temporary repos with isolated config, fixed identities and dates.
- `Tests/GitCoreTests/ValuesTests.swift`, `GitCommandTests.swift` — unit tests.
- `Tests/GitCoreTests/GitRunnerTests.swift`, `GitClientTests.swift` — integration tests.

## Change surface

**Values.** Each init validates and throws `GitError.invalidRequest(field:reason:)`.
```swift
public struct CommitHash: Sendable, Hashable { public init(_ raw: String) throws(GitError) }  // 4–64 lowercase hex
public struct RefName: Sendable, Hashable { public init(_ raw: String) throws(GitError) }     // refs/heads/…, refs/remotes/…, refs/tags/…
public struct RepoPath: Sendable, Hashable { public init(_ raw: String) throws(GitError) }    // relative, non-empty, no NUL
public enum Parent: Sendable, Hashable { case commit(CommitHash), emptyTree }
public enum LogScope: Sendable, Hashable { case all, head, ref(RefName) }
```
`RefName` rejects control characters, spaces, `..`, `@{`, a trailing `/` or `.lock`, and anything outside the three prefixes. `RepoPath` rejects a leading `/`.

**Requests.**
```swift
public enum GitRequest: Sendable, Hashable {
    case refs, log(LogScope), commit(CommitHash), changes(CommitHash, Parent)
    case fileDiff(commit: CommitHash, parent: Parent, path: RepoPath, oldPath: RepoPath?)
    case blobs([CommitHash])
}
public struct GitResponse: Sendable, Codable, Equatable { public let outputs: [String: String]; public let limit: Int? }
```

**Commands.** Every call runs `git` with these global options, in order, before the subcommand: `--no-pager --literal-pathspecs -c core.quotepath=off -c color.ui=never -c log.showSignature=false -c i18n.logOutputEncoding=UTF-8 -c diff.noprefix=false -c diff.mnemonicPrefix=false -c diff.suppressBlankEmpty=false -c diff.interHunkContext=0 -c core.fsmonitor=false`. The subcommand must be one of `rev-parse`, `rev-list`, `for-each-ref`, `log`, `show`, `diff-tree`, `diff`, `cat-file`; building any other is a programming error (precondition).

| Request | Command (after the global options) | Output keys |
|---|---|---|
| open (path) | `rev-parse --is-bare-repository`, then `rev-parse --path-format=absolute --show-toplevel --git-dir --git-common-dir --is-shallow-repository --show-object-format`, then `rev-list -n 1 --all` | parsed in Swift into `RepoInfo` |
| `refs` | `for-each-ref --format=%(objectname)%00%(*objectname)%00%(refname)%00%(symref)%00%(HEAD) refs/heads refs/remotes refs/tags`; `rev-parse -q --verify HEAD` (exit 1 means unborn: empty output) | `forEachRef`, `head` |
| `log` | `log --topo-order --max-count=50001 -z --format=%H%x00%P%x00%aN%x00%aE%x00%at%x00%s` + scope: all → `--branches --remotes --tags`, plus `HEAD` when it resolves; head → `HEAD`; ref → `--end-of-options <ref>`; then `--` | `log`, `limit` = 50000 |
| `commit` | `show -s --format=%H%x00%P%x00%aN%x00%aE%x00%at%x00%cN%x00%cE%x00%ct%x00%B --end-of-options <hash> --` | `show` |
| `changes` | `diff-tree -r -z -M -C --raw --numstat --no-ext-diff --no-textconv --end-of-options <parent or empty tree> <hash>` | `diffTree` |
| `fileDiff` | `diff --no-color --no-ext-diff --no-textconv -M -C --histogram -U3 --src-prefix=a/ --dst-prefix=b/ --end-of-options <parent or empty tree> <hash> -- [<oldPath>] <path>` | `diff` |
| `blobs` | `cat-file --batch-check=%(objectname) %(objecttype) %(objectsize)` with the ids on stdin; then `cat-file --batch` with the ids of blobs of 1,024 bytes or less | `check`, `small` |

The empty tree is `4b825dc642cb6eb9a060e54bf8d69288fbee4904` for SHA-1 repos and `6ef19b41225c5369f1c104d45d8d85efa9b057b53b14b4b9b939dd74decc5321` for SHA-256 repos, chosen from `RepoInfo.objectFormat`.

**Runner.**
```swift
public struct GitRunner: Sendable {
    public init(git: URL, environment: [String: String], timeout: Duration = .seconds(20), outputLimit: Int = 20 << 20)
    public func run(_ command: GitCommand, in directory: URL) async throws(GitError) -> String
}
```
- Environment: the given one, minus every inherited `GIT_*` variable, plus `GIT_OPTIONAL_LOCKS=0` and `GIT_TERMINAL_PROMPT=0`. Commands run directly, never through a shell.
- Reads stdout and stderr concurrently, so large outputs never block. Stdout is decoded as UTF-8 with invalid bytes replaced.
- Built on `Process`, `Pipe` and Dispatch only, not `FileHandle.bytes`, which swift-corelibs-foundation lacks (portability rule, summary decision 1).
- Kills git and throws `timeout` past the timeout, or `outputTooLarge` past the output limit. A non-zero exit that the command doesn't allow throws `failed(exitCode:stderr:)`, with stderr trimmed to 4 KB.

**Client.**
```swift
public struct RepoInfo: Sendable, Codable, Equatable {
    public let root: String, name: String, gitDir: String, commonDir: String, objectFormat: String, isShallow: Bool, hasCommits: Bool
}
public struct GitClient: Sendable {
    public static func open(_ path: URL, runner: GitRunner) async throws(GitError) -> GitClient
    public let repo: RepoInfo
    public func run(_ request: GitRequest) async throws(GitError) -> GitResponse
}

let client = try await GitClient.open(folderURL, runner: GitRunner(git: git, environment: ProcessInfo.processInfo.environment))
let response = try await client.run(.log(.all))
```
`open` throws `notARepository(path:)` outside a repo and `bareRepository(path:)` for a bare one. A subfolder opens its top level. `name` is the last component of `root`.

**GitError** gains `invalidRequest(field: String, reason: String)`, `notARepository(path: String)`, `bareRepository(path: String)`, `timeout`, `outputTooLarge`, `failed(exitCode: Int32, stderr: String)`.

**RepoBuilder.** Creates a repo in a temporary directory with `HOME` set to that directory, `GIT_CONFIG_NOSYSTEM=1`, `GIT_CONFIG_GLOBAL=/dev/null`, branch `main`, a fixed author and committer, and a date that advances by one minute per commit. It offers writing files (text and bytes), commit (including empty and empty-message commits), branch, checkout, merge (`--no-ff`, octopus), tag (lightweight and annotated), `update-ref` for fake remote branches, chmod, and removal of the directory. It runs git directly with these settings; it is test support, outside the read-only boundary.

## Verification

`swift test`:
- `ValuesTests`: accepted and rejected inputs for each value, one case per rule above.
- `GitCommandTests`: each request builds the expected argument array (literal arrays); user values appear only after `--end-of-options` or `--`; a path or ref beginning with `-` stays an operand.
- `GitRunnerTests` (processes, not git): `/bin/sleep` past a short timeout throws `timeout`; `/usr/bin/yes` past a small limit throws `outputTooLarge`; `/usr/bin/false` throws `failed`; inherited `GIT_DIR` doesn't reach the child (`/usr/bin/env` output).
- `GitClientTests` on a RepoBuilder repo (root commit, branch, `--no-ff` merge, annotated tag, rename, binary file), shared per suite:
  - `open` from a subfolder returns the top level, `sha1`, `hasCommits`;
  - an empty repo has `hasCommits` false; a plain folder throws `notARepository`; a bare repo throws `bareRepository`;
  - each request returns output containing a known hash or path (the merge's hash in `log`, the renamed path in `diffTree`, `Binary files` absent from `diff` of a text file);
  - `log(.ref(…))` for an unknown ref throws `failed`, not a crash.

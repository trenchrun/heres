# Step 1 — GitCore reads

## Goal

GitCore reads each commit's co-authors, the repo's worktrees and the `heres.agent` patterns. The `all` log scope takes other worktrees' detached HEADs. The page parses the new log field. Nothing visible changes yet: the page ignores the new outputs until steps 3 and 4.

## Files affected

- `Sources/GitCore/GitCommand.swift`: the `worktree` and `config` subcommands, the co-author log field, `worktrees`, `agentPatterns`, and `heads` in the `all` log.
- `Sources/GitCore/Values.swift`: `LogScope.all` carries `heads`.
- `Sources/GitCore/BridgeRequest.swift`: decodes `heads` for the `all` scope, with its limit.
- `Sources/GitCore/GitClient.swift`: the `refs` request adds the `worktrees` and `agentPatterns` outputs.
- `Sources/GitCore/RefreshFilter.swift`: another worktree's `HEAD` or `locked` file refreshes the refs.
- `Sources/RepoBuilder/RepoBuilder.swift`: a commit author, worktrees on an existing branch or a detached HEAD, and locking.
- `Sources/make-fixtures/main.swift`: the recorder replaces temporary paths in the `worktrees` output.
- `web/js/parse.js`: `parseLog` reads the seventh field into `coauthors`.
- `Tests/GitCoreTests/GitCommandTests.swift`, `BridgeRequestTests.swift`, `GitClientTests.swift`, `RefreshFilterTests.swift`, `GitRemoteTests.swift`: new and updated tests.
- `web/test/parse.test.js`: co-author parsing and the seven-field format.
- `web/test/fixtures/scripted.json`: regenerated.

## Change surface

### Git commands

- **`Subcommand`** gains `worktree` and `config`. Each has only the one builder below.
- **Log format:** `--format=%H%x00%P%x00%aN%x00%aE%x00%at%x00%s%x00%(trailers:key=Co-authored-by,valueonly,unfold,separator=%x1f)`.
  - The seventh field holds the co-authors' `Name <email>` values, in trailer order, separated by U+001F, or nothing.
  - `unfold` joins folded values. Git matches the key case-insensitively and reads only the trailer block.
- **`log(.all(heads:), headResolves:)`:** `--branches --remotes --tags`, then `HEAD` when it resolves. When `heads` isn't empty, `--end-of-options` and the hashes follow. Last comes `--`. Without heads, the arguments are as today.
- **`worktrees`:** `worktree list --porcelain -z`. Lines end with NUL, and records end with an empty line. The parser in step 4 relies on the `worktree`, `HEAD`, `branch`, `detached`, `bare`, `locked[ <reason>]` and `prunable <reason>` lines (summary, Approach 1).
- **`agentPatterns`:** `config -z --get-all heres.agent`, with exit codes 0 and 1 allowed. Each value is followed by NUL. An unset key gives exit 1 and no output.
- Both new commands are reads: `writes` false, no timeout override, run with the read environment.

```swift
public static let worktrees: GitCommand
public static let agentPatterns: GitCommand
```

### Types and requests

```swift
public enum LogScope: Sendable, Hashable {
    /// Branches, remote branches, tags and HEAD, and the commits `heads` reach: other worktrees' detached HEADs.
    case all(heads: [CommitHash])
    case head, ref(RefName)
    case range(base: CommitHash, head: CommitHash?)
}
```

- **`log` decoding:** with `scope` `"all"`, it reads `heads` as an array of hashes (the existing `hashes` param reader). An absent or null `heads` is `[]`.
  - More than `BridgeRequest.logHeadsLimit` (1,000) hashes throws `invalidRequest(field: "heads", reason: "has more than 1,000 hashes")`.
  - Other scopes ignore `heads`, as `all` ignores `base` and `head`.
- **`GitClient.run(.refs)`** outputs: `forEachRef`, `head`, `upstreams`, `remotes`, `worktrees`, `agentPatterns`.
- **`RefreshFilter.shouldRefresh`** is also true for `worktrees/<id>/HEAD` and `worktrees/<id>/locked` inside a git dir, where `<id>` is one path component. `.lock` files are still excluded. Only the common dir has `worktrees/`, so another worktree's checkout, add, remove, lock or unlock refreshes the refs.

```swift
let outputs = try await client.run(.refs).outputs
let log = try await client.run(.log(.all(heads: [detachedHead]))).outputs["log"]
```

### RepoBuilder (test support)

```swift
public func commit(_ message: String, allowEmpty: Bool = false, author: String? = nil) throws -> String  // author "Name <email>"
public func addWorktree(checkingOut branch: String, folder name: String) throws -> URL
public func addWorktree(detachedAt revision: String, folder name: String) throws -> URL
public func lockWorktree(_ folder: URL, reason: String?) throws
```

Worktree folders go beside the repo, in `directory/<name>`, as `addWorktree(branch:)` places them.

### Fixture recorder

- Given replacements of real path prefixes, the recorder rewrites the `refs` reply's `worktrees` output, longest prefix first.
- **Scripted repo:** the real path of `repo.root` becomes `/fixtures/scripted` (matching the recorded `repoInfo` root), and the real path of `repo.directory` becomes `/fixtures`.
- **`--from <repo>`:** the source repo's top level becomes `/fixtures/<name>`.
- Real paths resolve symlinks, since git prints `/private/var/…` for the temporary folder.

### Page

```js
/** @typedef {{ hash: string, parents: string[], author: string, email: string, time: number, subject: string,
               coauthors: { name: string, email: string }[] }} Commit */
```

- **`parseLog`:** seven fields per commit. An empty seventh field is `[]`. Each value splits at U+001F:
  - A value ending in `<…>` gives `name`, the text before the last `<`, trimmed, and `email`, the text inside.
  - Any other value is `{ name: value, email: '' }`.
  - A value's content never fails the parse: trailers are free text.

```js
const { commits } = parseLog(reply);  // commits[i].coauthors: [{ name: 'Claude Sonnet 5', email: 'noreply@anthropic.com' }]
```

## Verification

Tests first, per the `tdd` skill. `swift test`, `node --test 'web/test/**/*.test.js'`, and `swift run make-fixtures` all pass.

**New tests**
- `GitCommandTests`:
  - `worktrees` and `agentPatterns` arguments.
  - `agentPatterns` allows exits 0 and 1.
  - `.all(heads:)` with heads, both with and without a resolving HEAD.
  - Both new commands join `readCommands()`, so the read-only and timeout invariants cover them.
- `BridgeRequestTests`:
  - `heads` decodes, and null or absent is `[]`.
  - These are rejected with field `heads`: a non-array, a non-hash item, and 1,001 hashes.
  - `heads` is ignored for `head`, a ref and a range.
- `GitClientTests`, on temporary repos built with RepoBuilder:
  - The log's seventh field holds two co-authors (one written `co-authored-by`) and a folded value, unfolded.
  - It stays empty for a trailer-like line followed by more text, and for a subject-only `Co-authored-by: …` message.
  - `worktrees` lists a worktree on an existing branch, a detached one, a locked one with its reason, and a prunable one (folder removed). Paths are compared after resolving symlinks.
  - `agentPatterns` holds two locally configured values as `a\0b\0`.
  - `.log(.all(heads: [h]))` holds a commit only a detached worktree's HEAD reaches. The same scope without heads doesn't hold it.
  - After `.refs` in a repo with a prunable worktree, a snapshot of `.git` (files and modification times) is unchanged, and the prunable worktree's admin folder is still there.
- `RefreshFilterTests`:
  - `worktrees/wt/HEAD` and `worktrees/wt/locked` refresh.
  - These don't: `worktrees/wt/HEAD.lock`, `worktrees/wt/index`, `worktrees/wt/logs/HEAD`, `worktrees/wt/gitdir` and `worktrees/a/b/HEAD`.
- `parse.test.js`:
  - Co-authors from a synthetic log: none, one, two, and a value without an email.
  - Every scripted commit's `coauthors` is `[]` (the scripted repo gains trailers in step 2).

**Existing tests this step updates** (new behavior, not retirement)
- `GitCommandTests`: the `logFormat` constant gains the seventh field. `.log(.all, …)` call sites become `.all(heads: [])`.
- `BridgeRequestTests`: `logDecodesEachScope` and `logReadsBaseAndHeadOnlyForARange` expect `.all(heads: [])`.
- `GitClientTests`:
  - `refsOfAnEmptyRepoHaveNoHEAD`'s exact outputs gain `worktrees` (the main worktree, an all-zero HEAD, `branch refs/heads/main`) and `agentPatterns` `""`.
  - The `logHashes` helper strides by 7.
  - The `.log(.all)` call site changes.
- `GitRemoteTests`: the `.log(.all)` call site in `readRequestsLeaveTheGitDirUnchanged` changes.
- `parse.test.js`:
  - "rejects a field count that is not a multiple of 6" becomes 7, with a seven-field literal.
  - The NUL-ending and Unix-time rejections gain a seventh field, so they still reach the check they test.

**Fixtures:** after `swift run make-fixtures`, `scripted.json` differs only in:
- an empty seventh field per commit in each log reply;
- the refs reply's `worktrees` (the main worktree at `/fixtures/scripted`) and `agentPatterns` (`""`).

No temporary path (`/var/folders`, `/private/`) appears in the file. `scripted-edited.json` and `scripted-notes.json` are unchanged.

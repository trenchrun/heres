# Step 2 — The worktree overview in GitCore, its bridge request and fixtures

## Goal

GitCore builds the repository's worktree overview: the base, an entry per worktree with its state, descriptions, upstreams and last activity, the overlaps between worktrees, and cleanup hints. The page asks for it with `worktrees`, and the scripted fixtures record it. `GitClient.workBase()` gives the merge base the Review action opens from (used in step 3).

## Files affected

| File | Change |
|---|---|
| `Sources/GitCore/GitCommand.swift` | Builders: base refs, branch descriptions, upstream tracks, HEAD commit times |
| `Sources/GitCore/WorktreeOverview.swift` (new) | The model, `GitClient.worktreeOverview(full:)`, `GitClient.workBase()`, base detection, overlaps, hints, quoting, JSON |
| `Sources/GitCore/BridgeRequest.swift` | `worktrees {full}` |
| `Sources/Heres/Bridge.swift` | Answers `worktrees` with `{overview}` |
| `Sources/RepoBuilder/ScriptedRepo.swift` | Worktree states for the overview |
| `Sources/make-fixtures/main.swift` | Records `worktrees` with and without `full`, writing recorded paths everywhere in its reply |
| `web/test/fixtures/scripted.json` | Regenerated |
| `web/test/labels.test.js`, `web/test/parse.test.js` | Expectations for the scripted repo's new worktrees |
| `Tests/GitCoreTests/WorktreeOverviewTests.swift` (new) | Integration and rules |
| `Tests/GitCoreTests/GitCommandTests.swift` | The new builders |
| `Tests/GitCoreTests/BridgeRequestTests.swift` | `worktrees` decoding |
| `CLAUDE.md` | The parsing rule's exception, and GitCore's line in Architecture |

## Change surface

### Commands

| Builder | Command | Output the reader relies on |
|---|---|---|
| `baseRefs` | `for-each-ref --format=%(refname)%00%(symref)%00%(objectname) refs/remotes/origin/HEAD refs/heads/main refs/heads/master` | one line per existing ref. A symref's `objectname` is its target's commit, and a dangling symref isn't listed |
| `branchDescriptions` | `config -z --get-regexp ^branch\..*\.description$`, exit codes 0 and 1 | `branch.<name>.description\n<value>\0` per branch; nothing, with exit 1, when none is set |
| `upstreamTracks(_ branches: [RefName])` | `for-each-ref --format=%(refname)%00%(upstream)%00%(upstream:track,nobracket) <branches>` | `gone` in the third field for a configured upstream whose ref is missing |
| `headTimes(_ heads: [CommitHash])` | `log --no-walk=unsorted --format=%H%x00%ct <heads> --` | `<hash>\0<seconds>` per line |

For-each-ref patterns match by path prefix, so the readers keep exact names only. A branch name is the text between `branch.` and `.description`, which may hold dots. The last two commands are skipped when there are no branches or heads.

### Model

```swift
/// A repository's worktrees against its detected base, as the page, `heres worktrees` and `read_worktrees` show them.
public struct WorktreeOverview: Sendable, Equatable {
    public let base: WorktreeBase?
    public let commonDir: String
    /// One entry per worktree in `worktree list` order, without bare entries.
    public let entries: [WorktreeEntry]
    /// The overview as the bridge and the CLI hand it on.
    public var json: JSONValue { get }
}

public struct WorktreeBase: Sendable, Equatable {
    public let ref: String      // "refs/remotes/origin/main"
    public let name: String     // "origin/main"
    public let commit: CommitHash
}

public struct WorktreeEntry: Sendable, Equatable {
    public let worktree: Worktree
    public let isMain: Bool
    /// nil when prunable or failed.
    public let uncommitted: Int?
    // set only by a full read:
    public let description: String?
    public let upstreamGone: Bool
    public let lastActivity: Int?
    public let comparison: WorktreeComparison?
    public let overlaps: [WorktreeOverlap]
    public let hints: [WorktreeHint]
    /// Git's message when the worktree's reads failed; its other read fields are then nil.
    public let error: String?
}

public struct WorktreeOverlap: Sendable, Equatable { public let path: String; public let paths: [String] }
public struct WorktreeHint: Sendable, Equatable {
    public enum Kind: String, Sendable { case remove, unlock, prune }
    public let kind: Kind
    public let command: String
}

extension GitClient {
    /// Reads the overview; `full` adds descriptions, upstreams, last activity, comparisons, overlaps and hints. Throws only when the list or a
    /// repository-level read fails.
    public func worktreeOverview(full: Bool) async throws(GitError) -> WorktreeOverview
    /// The best merge base of the detected base and this worktree's HEAD; throws `failed` saying why there is none.
    public func workBase() async throws(GitError) -> CommitHash
}
```

**JSON** (`json`, the bridge's `overview`). The reply is the same shape with or without `full`. The fields only a full read sets are `null`, `false` or `[]` without it.

```json
{"base": {"ref": "refs/remotes/origin/main", "name": "origin/main", "commit": "<hash>"} | null,
 "commonDir": "/r/.git",
 "worktrees": [{
   "path": "/r/.claude/worktrees/a", "main": false, "branch": "refs/heads/worktree-a" | null, "head": "<hash>" | null,
   "locked": "agent running" | "" | null, "prunable": false, "uncommitted": 3 | null,
   "description": "…" | null, "upstreamGone": false, "lastActivity": 1764790000 | null,
   "comparison": {"ahead": 3, "behind": 2, "mergeBase": "<hash>" | null, "files": 30, "paths": ["…"],
                  "merged": null | {"by": "ancestry"} | {"by": "content", "commit": "<hash>"}} | null,
   "overlaps": [{"path": "/r/.claude/worktrees/b", "paths": ["README.md"]}],
   "hints": [{"kind": "remove", "command": "git -C '/r/.git' worktree remove '/r/.claude/worktrees/a'"}],
   "error": "…" | null}]}
```

**Example:**

```swift
let overview = try await client.worktreeOverview(full: true)
return .success(["overview": overview.json])
```

### Rules

1. **Base,** read in both modes, from `baseRefs`:
   - `refs/remotes/origin/HEAD`'s target, when it's listed;
   - else `refs/heads/main`, else `refs/heads/master`;
   - else nil.
   - `name` drops `refs/remotes/` or `refs/heads/`.
2. **Entries:**
   - `worktrees()`, bare entries dropped.
   - `isMain` marks the first entry, unless the list's first entry is bare.
   - Prunable entries get no reads.
   - Live entries get `state(of:base:full:)`, at most 4 at once, with `base.commit` when full.
   - A thrown error becomes that entry's `error`: `BridgeReply(error)`'s failure message, as `AppDelegate.showFailure` reads it.
3. **Full only:**
   - `description` from `branchDescriptions`.
   - `upstreamGone` from `upstreamTracks` over the live entries' branches.
   - `lastActivity`: the later of the HEAD's time (`headTimes` over the deduplicated heads) and `modified`.
4. **Overlaps** (full only):
   - They're computed among entries with a comparison that has a merge base and isn't merged.
   - For each other such entry sharing paths, it records that entry's path and the shared paths, sorted.
   - Overlaps follow list order.
5. **Hints** (full only, linked entries only). `q(x)` wraps x in single quotes, with each `'` written as `'\''`.
   - `prune`, `git -C q(commonDir) worktree prune`: when prunable and not locked.
   - `unlock`, `git -C q(commonDir) worktree unlock q(path)`: when locked, and either prunable or merged with `uncommitted == 0`.
   - `remove`, `git -C q(commonDir) worktree remove q(path)`: when live, merged, `uncommitted == 0`, and not locked.
6. **`workBase()`** detects the base as in rule 1, resolves HEAD, and returns `mergeBases(base, head).first`. It throws `failed` with these messages:
   - "No base branch: origin/HEAD, main and master don't exist."
   - "HEAD has no commits yet."
   - "`<name>` and HEAD have no merge base."

### Bridge

- `worktrees {full}` (`full` a boolean, required) decodes to `BridgeRequest.worktrees(full:)`.
- The bridge replies `{overview}` from its own client, or the failure for a thrown `GitError`.

### Fixtures

**`ScriptedRepo`** adds these states, without changing main's commits, so that recorded hashes stay. The base is the existing `origin/main`.

| State | Example |
|---|---|
| A live linked worktree with uncommitted changes | `y`: a modified tracked file and an untracked one |
| Two live worktrees whose changes since the base share a path | `y`'s edit, and another worktree's commit to the same file |
| A clean linked worktree merged by content | a branch off an older commit whose commit writes a file as a later `origin/main` commit does |
| A branch description | on `y`'s branch |
| A gone upstream | a branch whose `branch.<name>.remote` and `.merge` are set, without the remote-tracking ref |

- The existing worktrees stay as they are: `x` locked, `agent-detached`, and the prunable `stale`.
- Every path the scripted worktrees' status lists gets `touch`'s fixed date, so `lastActivity` records the same on each run.

**The recorder:**
- It records `worktrees` with `full` false and true.
- It replaces each real path with its recorded path in every string of the reply: paths, overlaps, hints' commands and `commonDir`. That uses the mapping `recordingPaths` already uses (`Sources/make-fixtures/main.swift:115`).

**`CLAUDE.md`:**
- Rules: "Parsing lives in JS" gains the exception "and the worktree overview, which GitCore computes for the page, the CLI and the MCP server".
- Architecture: GitCore's line adds reading working files' modification times, and computing the worktree overview.

## Verification

- **`GitCommandTests`:** the four builders' arguments and allowed exit codes.
- **`BridgeRequestTests`:** `worktrees` with `full` true and false; `full` missing or not a boolean names `full`.
- **`WorktreeOverviewTests`,** on `RepoBuilder` repos:
  - **Base:**
    - origin/HEAD's target;
    - a dangling origin/HEAD falls back to main;
    - master when there's no main;
    - none at all.
  - **Entries:**
    - Bare entries are left out.
    - `isMain`.
    - A prunable entry has no reads.
    - A worktree whose folder becomes unreadable gets `error`, and the others still have their fields.
  - **Full fields:**
    - a description with a newline;
    - a branch name with dots;
    - a gone upstream;
    - `lastActivity` from the HEAD time, and from a newer touched file.
  - **Overlaps:**
    - a shared path in both entries;
    - a merged entry left out;
    - an entry without a merge base left out.
  - **Hints:**
    - each kind's conditions, and none for the main worktree;
    - quoting of a path with a space and a `'`;
    - each command, run through `/bin/sh -c` in the test's temporary repo, removes, unlocks or prunes as printed. That checks the quoting a user's shell sees.
  - **`workBase()`:** the merge base, and each failure's message.
  - **JSON:** the shape with and without `full`.
- **Fixtures:** `swift run make-fixtures`. The new requests appear in `scripted.json`. Hashes of the existing commits don't change. `node --test 'web/test/**/*.test.js'` passes with the updated worktree expectations.
- **Commands:** `swift test --filter WorktreeOverviewTests`, then `swift test`.

## Left to later steps

The page's use of `worktrees` (steps 3 to 5), `showWorktree`'s `open` (step 3), and the CLI and MCP forms (steps 6 and 7).

# Step 5 — Removing worktrees and deleting branches: GitCore and the bridge

## Goal

GitCore gains its two new writes: removing a linked worktree and deleting a local branch. Each checks just before writing that its target is still what the page showed. A Clean Up run batches them with a result per item. The bridge exposes them as `removeWorktree`, which confirms in a native sheet, and `cleanUp`. The boundary rule names them.

## Files affected

| File | Change |
|---|---|
| `Sources/GitCore/GitCommand.swift` | Subcommand `branch`; writing builders `removeWorktree` and `deleteBranch` |
| `Sources/GitCore/WorktreeCleanup.swift` | New: the targets, the request and result types, and `GitClient.removeWorktree(_:)`, `deleteBranch(_:)` and `cleanUp(_:)` |
| `Sources/GitCore/BridgeRequest.swift` | New requests `removeWorktree` and `cleanUp`, with their limits |
| `Sources/Heres/Bridge.swift` | Answers both: the confirmation sheet, the writes, the window's worktree re-read |
| `Sources/Heres/WorktreePage.swift` | Hands the bridge its `onRefsChange` as the closure that re-reads the window's worktrees |
| `Sources/make-fixtures/main.swift` | Both kinds join the actions that write and aren't recorded |
| `Tests/GitCoreTests/GitCommandTests.swift` | The builders' arguments; `actionCommands()` includes them, so the existing check that only action builders write covers them |
| `Tests/GitCoreTests/WorktreeCleanupTests.swift` | New: integration tests on temporary repos |
| `Tests/GitCoreTests/BridgeRequestTests.swift` | Decoding both requests and their rejections |
| `CLAUDE.md` | Architecture's GitCore bullet and the rule's actions (see below) |
| `.claude/skills/tdd/SKILL.md` | Boundary item 4: only the action builders build writing commands: Fetch, Pull, Download, removing a worktree and deleting a branch |

## Change surface

### Git commands

Both run with `writes: true` and the action timeout, in the repository's common dir: removing a worktree must not depend on being inside it.

| Builder | Command | Notes |
|---|---|---|
| `removeWorktree(_ root: String)` | `worktree remove --end-of-options <root>` | `root` as `worktree list` prints it. No `--force`: git refuses dirty, locked and submodule-holding worktrees. It deletes git-ignored files. A missing folder removes only the record |
| `deleteBranch(_ name: RefName)` | `branch -D --end-of-options <short name>` | The name without `refs/heads/`. git refuses a branch checked out in any worktree, and deletes its reflog and `branch.<name>.*` config |

Checked on Apple git 2.39.5 from `<repo>/.git`: both commands with `--end-of-options`, a clean worktree with an ignored file, a folder-missing worktree, and `branch -D` refusing a branch checked out elsewhere.

### Types and methods

```swift
/// A worktree to remove, with the HEAD the page showed for it (nil when unborn).
public struct WorktreeTarget: Sendable, Equatable { public let path: String; public let head: CommitHash? }

/// A local branch to delete (`refs/heads/…`), with the tip the page showed for it.
public struct BranchTarget: Sendable, Equatable { public let name: RefName; public let tip: CommitHash }

/// One Clean Up run: its worktrees are removed first, then its branches deleted.
public struct CleanupRequest: Sendable, Equatable { public let worktrees: [WorktreeTarget]; public let branches: [BranchTarget] }

/// Each item's outcome in the request's order: nil when it was removed, else why not.
public struct CleanupResult: Sendable, Equatable { public let worktrees: [String?]; public let branches: [String?] }

extension GitClient {
    /// Removes a linked worktree still listed as the page showed it; throws `failed` with the reason or git's message.
    public func removeWorktree(_ target: WorktreeTarget) async throws(GitError)
    /// Deletes a local branch still at the tip the page showed; throws `failed` with the reason or git's message.
    public func deleteBranch(_ target: BranchTarget) async throws(GitError)
    /// Runs the removals, then the deletions, one at a time; a failure doesn't stop the rest.
    public func cleanUp(_ request: CleanupRequest) async -> CleanupResult
}

let result = await client.cleanUp(CleanupRequest(worktrees: [target], branches: [branch]))
```

**Checks before writing (the decision).** Each failure throws `failed` with exit code 0 and one of these messages, and nothing is written:

1. **A worktree, from a fresh `worktree list`:**
   - It is listed and not bare: "<path> isn't a worktree of this repository anymore."
   - It isn't the first listed (main) worktree: "The main worktree can't be removed."
   - It isn't the client's own worktree: "The worktree this page shows can't be removed from it."
   - It isn't locked: "<folder name> is locked." or "<folder name> is locked: <reason>."
   - Its HEAD equals the target's: "<folder name>'s HEAD moved since the list was read."
2. **A branch,** read with the existing `resolveCommit` on `refs/heads/<name>`:
   - It exists: "<short name> no longer exists."
   - It points at the tip: "<short name> moved to <short hash> since the list was read."
3. git's own refusals reach the caller as its message, through the existing `GitError.failed`.

A result's message for an item is the text `BridgeReply(error)` carries.

### Bridge requests

| Kind | Params | Reply |
|---|---|---|
| `removeWorktree` | `path`: an absolute folder path (`folder`), `head`: a full hash or `null`, `agentSession`: boolean | `{ removed: boolean }` |
| `cleanUp` | `worktrees`: `[{ path, head }]`, `branches`: `[{ name, tip }]` | `{ worktrees: [{ path, error: string\|null }], branches: [{ name, tip, error: string\|null }] }`, in the request's order |

- **Decoding rejects:**
  - a branch name outside `refs/heads/`;
  - a duplicate path or name;
  - more than 100 worktrees or 1,000 branches;
  - a request with neither worktrees nor branches;
  - unknown params.
- **`removeWorktree`:**
  - The bridge shows an `NSAlert` sheet on the page's window. Title: "Remove the worktree “<folder name>”?"
  - Its text, when the folder exists: "Its folder <path, with ~> is deleted, git-ignored files such as .env and build output included. Its branch is kept." When the folder is missing: "Its folder is already gone. Heres removes its record."
  - With `agentSession`, the text adds "A Claude Code session is open in it."
  - Buttons: Remove, styled as destructive (`hasDestructiveAction`), and Cancel, which Escape picks.
  - Cancel replies `removed: false`. Remove runs `client.removeWorktree`. On success the bridge runs the re-read closure and replies `removed: true`. A thrown error becomes its failure reply.
  - Without a window, the reply is the failure `windowClosed`.
- **`cleanUp`:** no sheet; the page's overlay is the confirmation. The bridge runs `client.cleanUp` and runs the re-read closure when any worktree was removed.
- **The re-read closure** is `RepoWindowController.readWorktrees`, already passed to the page as `onRefsChange`. Its `apply` closes hidden pages of worktrees no longer listed, as today.

```js
const { removed } = await bridge.request('removeWorktree', { path: row.path, head: row.head, agentSession: row.agent !== null });
```

### `CLAUDE.md`

- **Architecture, GitCore:** "…and the user's Fetch, Pull, Download, Remove and Clean Up actions".
- **Rules:** "The exceptions are the three user actions." becomes "The exceptions are the user actions." After Download, add:

  "Remove runs `git worktree remove` on a linked worktree, which deletes its folder with its git-ignored files. Clean Up removes worktrees the same way, then deletes local branches with `git branch -D`. Each first checks that its target is still what the page showed: the same HEAD or tip, listed, unlocked, and not the main worktree or the page's own."

## Verification

- `swift test --filter GitCommandTests`: both builders' arguments, `writes`, and the action timeout.
- `swift test --filter WorktreeCleanupTests`, on repos built with `RepoBuilder`:
  - **Removal:**
    - removes a clean linked worktree: its folder is gone, an ignored file in it included; it's no longer listed; its branch remains;
    - removes a folder-missing worktree's record;
    - each check refuses with its message and leaves the worktree: unlisted path, main worktree, the client's own worktree, locked with and without a reason, moved HEAD;
    - git's refusal of a worktree with an untracked file reaches the error, and the folder stays;
    - works from a linked worktree's client.
  - **Deletion:**
    - deletes a branch and its `branch.<name>.*` config;
    - refuses a missing branch and a moved tip;
    - git's refusal of a branch checked out in a worktree reaches the error.
  - **`cleanUp`:**
    - a branch checked out in a worktree that the same run removes first is deleted;
    - a failed item doesn't stop the next;
    - results come in the request's order.
- `swift test --filter BridgeRequestTests`: both kinds decode, with each rejection above.
- `swift test` passes as a whole. The sheet is checked in step 6's launch.

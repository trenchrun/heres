# Step 1 — GitCore and bridge: switching, Bring Changes, New Branch

## Goal

GitCore can switch to a local branch, a remote branch or a new branch, with its checks, questions, Bring Changes and Switch and Pull. It can also create a branch without switching and read each branch's ahead/behind counts. The bridge exposes all of it, and the app turns GitCore's questions into sheets. No page uses it yet.

## Files affected

- `Sources/GitCore/GitCommand.swift`: the `switch` and `stash` subcommands; the read builders `tracks`, `headBranch`, `leftBehindCount` and `stashEntries`; the action builders for switching, creating a branch and the stash.
- `Sources/GitCore/GitRequest.swift`: `GitRequest.tracks(RefName?)`.
- `Sources/GitCore/GitClient.swift`: runs `.tracks`.
- `Sources/GitCore/Checkout.swift` (new): the switch types, `GitClient.switchBranch` and `GitClient.createBranch`.
- `Sources/GitCore/BridgeRequest.swift`: decodes `tracks`, `switchBranch` and `createBranch`.
- `Sources/GitCore/BridgeReply.swift`: the `switchBranch` reply.
- `Sources/Heres/Bridge.swift`: handles `switchBranch` with the sheets and `createBranch`, and rereads the worktrees after a switch, as a removal does.
- `Tests/GitCoreTests/GitCommandTests.swift`: the builders' arguments and `writes`.
- `Tests/GitCoreTests/CheckoutTests.swift` (new): integration on temporary repos.
- `Tests/GitCoreTests/GitRemoteTests.swift`: `tracks` on a clone. `withClone` becomes internal so `CheckoutTests` can share it.
- `Tests/GitCoreTests/BridgeRequestTests.swift` and `Tests/GitCoreTests/BridgeReplyTests.swift`: decoding and the reply.
- `CLAUDE.md`: the edits below.
- `.claude/skill-notes/tdd.md`: item 4 names the new writing builders: switching, creating a branch and the stash commands.

## Change surface

### Git commands

Every positional argument comes after `--end-of-options`, and every option value is written as `--option=value`.

| Builder | Command | Writes |
|---|---|---|
| `tracks(RefName?)` | `for-each-ref --format=%(refname)%00%(upstream:track,nobracket)` over `refs/heads`, or over the one branch | no |
| `headBranch` | `rev-parse --symbolic-full-name HEAD`: prints `refs/heads/<name>`, or `HEAD` when detached | no |
| `leftBehindCount` | `rev-list --count HEAD --not --branches --tags --remotes --` | no |
| `stashEntries` | `log -g --format=%gd%x00%H%x00%gs refs/stash`, allowing the exit code git gives when `refs/stash` doesn't exist | no |
| `switchTo(RefName)` | `switch --no-guess --quiet --no-progress --no-recurse-submodules --end-of-options <short name>`, with exit 1 allowed | yes |
| `createTracking(local:remote:)` | `switch` with the same options, `--create=<local> --track --end-of-options <full remote ref>`, with exit 1 allowed | yes |
| `createAndSwitch(RefName, start:)` | `switch` with the same options, `--create=<name> --no-track --end-of-options <start hash>`, with exit 1 allowed | yes |
| `createBranch(RefName, start:)` | `branch --no-track --end-of-options <name> <start hash>` | yes |
| `stashPush(message:)` | `stash push --include-untracked --quiet --message=<message>` | yes |
| `stashApply(CommitHash)` | `stash apply --index --quiet <hash>`, with exit 1 allowed | yes |
| `stashDrop(entry:)` | `stash drop --quiet stash@{<n>}`, where `n` comes only from `stashEntries` | yes |

- `tracks`' output: each line is `<ref>\0<track>`, and `<track>` is one of `ahead N`, `behind N`, `ahead N, behind M`, `gone`, or empty. `for-each-ref` prints these untranslated.
- The switch builders allow exit 1 so the flow can read git's message, and tell a blocked switch from a failing post-checkout hook by whether HEAD moved.
- All of them carry the action timeout.

### Types (`Checkout.swift`)

```swift
/// What the page showed as checked out: its branch, nil when detached, and its commit.
public struct ShownHead: Sendable, Equatable { public let branch: RefName?; public let commit: CommitHash }

/// Where a switch goes: a local branch, a new local branch tracking a remote one, or a new branch at a commit.
public enum SwitchTarget: Sendable, Equatable {
    case branch(RefName, tip: CommitHash)
    case remote(RefName, tip: CommitHash)
    case create(RefName, start: CommitHash)
}

public struct SwitchRequest: Sendable, Equatable {
    public let head: ShownHead, target: SwitchTarget, pull: Bool, agentSession: Bool
}

/// A question asked before the switch goes on; false cancels it.
public enum SwitchQuestion: Sendable, Equatable { case agentSession, leaveCommits(count: Int), bringChanges(gitMessage: String) }

/// What a Bring Changes stash came to.
public enum StashOutcome: Sendable, Equatable { case restored, kept(name: String, gitMessage: String) }

/// A finished switch: the branch now checked out, and what else happened.
public struct SwitchResult: Sendable, Equatable {
    public let branch: RefName, stash: StashOutcome?, pullError: String?, hookError: String?
}
```

### GitClient

```swift
/// Runs a switch from its checks to its outcome; nil when an answer cancels it; throws `failed` with the refusal or git's message.
public func switchBranch(_ request: SwitchRequest, ask: @Sendable (SwitchQuestion) async -> Bool) async throws(GitError) -> SwitchResult?
/// Creates a branch at a commit, without switching or tracking; throws `failed` with the refusal or git's message.
public func createBranch(_ name: RefName, at start: CommitHash) async throws(GitError)

let result = try await client.switchBranch(request) { question in await sheets.ask(question, target: request.target) }
```

The flow of `switchBranch` is the decision, so here it is in order:

1. **HEAD.** Read HEAD's branch (`headBranch`) and commit (`head`). Refuse with "HEAD moved since the page read it." unless both match `request.head`.
2. **The target:**
   - `.branch`: a ref under `refs/heads/` whose tip is still `tip`, else "`<name>` moved since the page read it." or "`<name>` no longer exists.".
   - `.remote`: a ref under `refs/remotes/` whose tip is still `tip`.
     - The local name is the ref without `refs/remotes/<remote>/`, where `<remote>` is the longest configured remote (`remote`) that prefixes it.
     - Refuse with "A local branch `<name>` already exists." when that branch exists, or when no remote matches.
   - `.create`: refuse with "A branch named `<name>` already exists." when it exists. The start must resolve to a commit.
3. **The agent question.** When `agentSession` is set, ask `.agentSession`.
4. **The left-behind question.** When HEAD is detached, and the target isn't `.create` at HEAD's commit, count with `leftBehindCount`. When the count is above 0, ask `.leaveCommits(count:)`.
5. **The switch.** Run the target's builder.
   - Exit 0: switched.
   - A non-zero exit after HEAD's branch changed: switched, with git's message as `hookError`.
   - Exit 1 with HEAD unchanged: blocked. Ask `.bringChanges(gitMessage:)` with git's message, and run Bring Changes (step 7) on true.
   - Anything else: throw git's error.
6. **Switch and Pull.** When `pull` is set, run `fetchBranchRemote`, then `fastForward`. A failure becomes `pullError`, with git's message, and the switch stands.
7. **Bring Changes:**
   1. Note `refs/stash`'s newest hash, if any. Run `stashPush` with the message `Heres: <from> → <to>`, using short names, or the short hash when detached.
   2. Read the newest entry. If it is unchanged, nothing was stashed: throw git's original refusal. If its subject doesn't end with the message, throw a refusal saying that the changes are in `git stash list`.
   3. Switch, as in step 5. If the switch fails, apply the stash by hash on the unchanged HEAD, drop it, and throw the switch's error.
   4. When `pull` is set, pull as in step 6, now on a clean tree.
   5. Apply the stash by hash. When it applies, look up its entry by hash and drop it: `.restored`. When applying fails, or the entry can't be found or dropped: `.kept(name:gitMessage:)`.
   - From the stash onwards, every error thrown names the stash that holds the changes, unless they were applied and the stash dropped.
- `createBranch` refuses an existing name, then runs `createBranch(…, start:)`.

### Bridge requests

| Kind | Params | Reply |
|---|---|---|
| `tracks` | `branch?`: a ref under `refs/heads/` | `{tracks}`, the raw output |
| `switchBranch` | `head: {branch: string\|null, commit}`, `target`, `pull: bool`, `agentSession: bool` | see below |
| `createBranch` | `name`, `start` | `{}` |

- **`target`** is `{branch, tip}`, `{remote, tip}` or `{create, start}`.
  - `create` and `name` are short names, read as `refs/heads/<name>` through `RefName`. A leading `-` and `HEAD` are refused.
  - Hashes are full length.
  - `pull: true` is accepted only with a `branch` target.
  - Unknown keys are refused, as `removeWorktree` refuses them.
- **The `switchBranch` reply:**
  - `{switched: false}` when an answer cancelled it;
  - else `{switched: true, branch, stash?, pullError?, hookError?}`, where `stash` is `{restored: true}` or `{restored: false, name, message}`.
  - Refusals and git errors reply as failures with their message, as the other actions do.

### The app's sheets (`Bridge.swift`)

Each question becomes a sheet on the window, as Remove's sheet is shown. The target's short name is shown as `<target>`. No window means the answer is false.

| Question | Message | Informative text | Buttons |
|---|---|---|---|
| `.agentSession` | "A Claude Code session is working in `<folder>`." | Switching to `<target>` changes the files it's working on. | Switch, Cancel |
| `.leaveCommits(n)` | "Leave `<n>` commits behind?" | HEAD is detached, and no branch, tag or remote branch contains them. The reflog still reaches them. | Switch (destructive), Cancel |
| `.bringChanges(m)` | "Switching to `<target>` would overwrite your changes." | Git's message, then: Bring Changes stashes them, switches, and restores them on `<target>`. If they conflict, the files are marked and the stash keeps a copy. | Bring Changes, Cancel |

After a reply with `switched: true`, the bridge rereads the window's worktrees, since the worktree's branch changed.

### `CLAUDE.md` edits

- **Architecture, the GitCore bullet:** "the user's Fetch, Pull, Download, Remove and Clean Up actions" becomes "the user's Fetch, Pull, Download, Switch, New Branch, Remove and Clean Up actions".
- **Rules, after the sentence on Download,** two new sentences:
  - "Switch runs `git switch` to a local branch, to a new local branch tracking a remote branch, or to a new branch at a commit, and runs the post-checkout hook. When local changes block it, Bring Changes, chosen in a sheet, stashes them with untracked files, switches, then applies that stash by hash and drops it, keeping it when applying conflicts. Switch and Pull then runs Pull's commands."
  - "New Branch creates a branch with `git branch`, never tracking an upstream."
- **The sentence "Each first checks that its target is still what the page showed"** gains "the same HEAD and branch tip" for Switch.

## Verification

Tests come first, following the `tdd` skill.

- **`GitCommandTests`:**
  - each new builder's arguments;
  - the read builders don't write and the action builders do;
  - names and refs that look like options are passed after `--end-of-options` or as `--option=value`.
- **`BridgeRequestTests`:**
  - each request decodes;
  - the refusals: a missing or short hash, a `create` name with a leading `-`, a space or `..`, `HEAD`, `pull` with a `remote` or `create` target, a `branch` target outside `refs/heads/`, unknown keys.
- **`BridgeReplyTests`:** the reply's shapes, cancelled, plain, kept stash, pull error and hook error.
- **`GitRemoteTests`:** `tracks` reports `behind N`, `ahead N, behind M`, `gone` and empty, for all branches and for one. The read-only test that checks the git dir stays unchanged includes `tracks`.
- **`CheckoutTests`,** on temporary repos and `withClone`, with scripted answers to the questions. Each test checks the branch, the working tree, and `git stash list` afterwards:
  - **plain switching:**
    - a clean switch;
    - a change to a file both branches share comes along, without a question;
  - **blocked switches:**
    - declining Bring Changes leaves everything as it was;
    - Bring Changes on a non-conflicting change restores it, staged part staged and untracked file included, and leaves no stash;
    - Bring Changes on a conflicting change leaves conflict markers and `.kept`, with the stash present;
    - an untracked file the target tracks leaves the tracked changes restored and `.kept`;
    - a stash made by another worktree between the stash and its apply isn't applied or dropped;
  - **git's refusals:**
    - a branch checked out in another worktree, and a merge in progress, throw git's message and stash nothing;
  - **after the switch:**
    - a failing post-checkout hook gives `hookError`, and the switch stands;
  - **remote branches:**
    - a remote branch creates a local branch with `branch.<name>.remote` and `.merge` set;
    - a taken name refuses;
    - a remote whose name has a slash resolves by the longest remote;
  - **detached HEAD:**
    - with commits only HEAD holds, it asks `.leaveCommits` with their count, and declining cancels;
    - `.create` at HEAD's commit doesn't ask;
  - **Switch and Pull:**
    - it fast-forwards the target;
    - a diverged target gives `pullError` and stays switched;
    - with Bring Changes, it pulls before restoring;
  - **the agent question:** `agentSession` asks, and declining cancels before any write;
  - **moved state:** a moved HEAD or tip refuses before any write;
  - **`createBranch`:** it creates without switching or tracking, and refuses a taken name;
  - **`.create` with a start other than HEAD:** blocked by local changes, it goes through Bring Changes.
- **Commands:** `swift test`.
- The sheets are checked at step 2's launch.

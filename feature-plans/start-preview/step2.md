# Step 2: Running it in the app

## Goal

The app starts the command an entry names after asking, watches it, keeps its output, and stops it with everything it started. The page doesn't offer it yet.

## Files affected

| File | Change |
|---|---|
| `Sources/Heres/ShellEnvironment.swift` | New: the login shell's environment, its fallback, and a program found on a PATH |
| `Sources/Heres/ServerRuns.swift` | New: the servers Heres runs, their output and their records |
| `Sources/Heres/ServerFinder.swift` | Passes the worktree's started servers, and adds each run to the reply |
| `Sources/Heres/Bridge.swift` | Answers both requests; the question; the approvals; `serversChanged`; stops servers before Remove and Clean Up |
| `Sources/Heres/AppWords.swift` | The question's texts |
| `Sources/Heres/WorktreePage.swift`, `RepoWindowController.swift` | Pass `ServerRuns` down; a page that closes stops its worktree's servers, and a mode change without `startPreview` or `sitePreview` active stops the window's |
| `Sources/Heres/AppDelegate.swift` | Owns `ServerRuns`; stops left-over servers at launch and all of them at quit |
| `Tests/AppTests/ShellEnvironmentTests.swift`, `ServerRunsTests.swift` | New |
| `Tests/AppTests/AppWordsTests.swift` | The question |
| `CLAUDE.md` | The edits the [summary](summary.md#scope) names |

## Change surface

### The environment

```swift
/// Reads the environment the user's terminal has, from their login shell.
struct ShellEnvironment: Sendable {
    init(shell: URL, home: URL, inherited: [String: String], timeout: Duration)
    func read() async -> [String: String]
    static func find(_ program: String, folder: URL, path: String) -> URL?
}

let environment = await shell.read()
let npm = ShellEnvironment.find("npm", folder: folder, path: environment["PATH"] ?? "")
```

- **Command:** the user's shell from the password database, with `-l -i -c` and `/usr/bin/env -0 > '<file>'`. It runs in the home folder with nothing on stdin and its own output dropped. The file is new, readable only by the user, in the temporary folder, and deleted after reading. The code relies on `NAME=value` records that each end in NUL.
- **Why a file:** what a profile prints doesn't mix in, and a background process that keeps the output open can't block the read.
- `read()` leaves out `PWD`, `OLDPWD`, `SHLVL` and `_`.
- It falls back when the shell can't start, fails, passes 10 seconds, or writes no PATH: the inherited environment, with `/opt/homebrew/bin` and `/usr/local/bin` first on PATH. A shell past its time is stopped with its group.
- `find`: a name without `/` is looked up in PATH's absolute folders, in order. One with `/` is relative to `folder`, or absolute. It must be an executable file.

### The runs

```swift
/// The site servers Heres started, by worktree: starts, watches and stops them.
@MainActor
final class ServerRuns {
    init(records: URL, shell: ShellEnvironment)
    func start(_ server: LaunchServer, in worktree: RepoKey) async throws(ServerRunError) -> UUID
    func stop(_ id: UUID) async
    func stopAll(in worktree: RepoKey) async
    func started(in worktree: RepoKey) -> [StartedServer]
    func run(_ id: UUID) -> ServerRun?
    func stopLeftOver() async
    func stopAllNow()
    var onEnd: (@MainActor (RepoKey) -> Void)?
}

/// A server Heres started: the end of its output, and why it failed, nil while it runs.
struct ServerRun: Sendable, Equatable { let id: UUID, output: String, reason: String? }

let id = try await runs.start(entry, in: RepoKey(root: client.repo.root))
```

`ServerRunError` has the reply's codes: `portTaken`, `programMissing`, `startFailed`, each with its message.

- **Starting and stopping** follow the [summary's rules](summary.md#starting-a-server).
- **One run per entry and worktree.** Starting one that starts or runs gives its id. Starting a failed one replaces it.
- **A start still under way** when its worktree's servers are stopped starts nothing.
- **The group.** After the start, Heres checks that the process leads its own group. If it doesn't, only the process is signalled.
- **The end.** Checked when the first process exits and at each lookup: a group that still has processes still runs. `reason` is "It ended with exit code 127" or "It was ended by signal 9".
- **The reply's `phase`** is `failed` with a `reason`, else `running` when `resolve` found the server running, else `starting`.
- `started(in:)` includes failed runs, so that `resolve` gives them to their entries.
- **A failed run** stays until its entry starts again, changes, or runs by other means, or until the page closes.
- **Output:** stdout and stderr together, the last 16 KB, decoded as UTF-8 with invalid bytes replaced. It's only in memory.
- `stopAllNow()` is for quitting: it blocks for at most 2 seconds, then sends `SIGKILL`. It runs before an update reopens the app.

### The question and the approvals

- `UserDefaults`, `approvedServers.<common dir>`: a list of texts, each the folder, a newline and the command's text. The last 50 are kept. A malformed value counts as none.
- A sheet on the page's window, unless the command is in the list. Pressing Start adds it. Cancel replies `{started: false}`.

  | Part | Text |
  |---|---|
  | Title | Start “web”? (without a name: Start this site's server?) |
  | Detail | Heres runs this in “Website”: / the command's text / It runs this project's own code on your Mac, which may write files in the folder. Heres stops it when this window closes, and asks again only if .claude/launch.json changes the command. |
  | Buttons | Start, Cancel |

- The folder's name is the worktree's, followed by the entry's folder when it has one.
- `launchChanged`: "`.claude/launch.json` changed since Heres showed this command. Check it and start again."

### Stopping from elsewhere

- Remove and Clean Up stop a worktree's servers once the user confirmed, before git deletes it.
- Until step 3 adds the `startPreview` tool, it counts as off, so any mode change stops the servers.
- A closing page doesn't wait for its servers to end. Quitting does.

### Records

`started-servers.json`, beside `settings.json`: a list of `{pid, started, owner: {pid, started}}`, written after each start and end. A malformed file is logged and replaced. `stopLeftOver()` stops an entry's group only when its process runs with that start time, leads its group, and its owner no longer runs. It keeps the records of another running Heres.

## Verification

- `ShellEnvironmentTests`, with scripts as shells: variables with newlines, a noisy profile, a background process holding the output, a failing shell, a slow one with a short time limit, the file deleted each time; `find` with a bare name, a relative path, a folder and a missing program.
- `ServerRunsTests`, with scratch scripts as servers, short waits and a scratch records file:
  - a script that listens goes from `starting` to `running`, on its `PORT`;
  - a taken port is moved, or refused with `autoPort: false`;
  - a script that exits is `failed` with its output and reason, and only the last 16 KB of a long one;
  - a script with a child: both end on `stop`, also when they ignore `SIGTERM`;
  - a first process that exits while its child listens still runs;
  - stopping during a start leaves nothing running;
  - a left-over server is stopped; one whose owner runs, or whose start time differs, is kept;
  - a folder reached through a symlink out of the worktree is refused.
- Approvals: asked once, again after the text or the folder changes, and per repository.
- No test leaves a process running or uses the user's shell, defaults or Application Support.
- `swift test`, `scripts/build.sh debug`.

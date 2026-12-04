# Step 1 — Recording sessions' statuses

## Goal

`heres hook` takes Claude Code's session, prompt, tool, permission, notification, stop and end events, and keeps one record per session in Heres' Application Support folder. The record holds the session's worktree, state and task, and the Claude Code process that tells whether it's still running. Nothing reads the records yet beyond the tests and the headless check. Steps 2 to 4 route and show them.

## Files affected

- `Package.swift`: the `ProcessLookup` target (depends on GitCore). `Heres`, `heres-cli` and `CLITests` depend on it.
- `Sources/ProcessLookup/ProcessLookup.swift` (new): the ancestor walk and the running check, with Darwin `sysctl`.
- `Sources/GitCore/AgentSession.swift` (new): `AgentSession`, `SessionProcess`, the sessions folder's reads, writes and removal, and liveness.
- `Sources/GitCore/AgentSettings.swift`: the keys `agentStatus`, `taskDescriptions` and `dockBadge`.
- `Sources/heres-cli/Hook.swift`: event parsing, the state rules, recording, and the delivery kept for `UserPromptSubmit`.
- `Sources/heres-cli/CLI.swift`: `.hook` passes the environment, the process and the repo lookup, and maps `HookResult` to the exit code. The help describes the hook's events.
- `Tests/GitCoreTests/AgentSessionTests.swift` (new), `Tests/GitCoreTests/AgentSettingsTests.swift`.
- `Tests/CLITests/HookTests.swift`: the new events, and the existing inputs gain `session_id`.
- `Tests/CLITests/ProcessLookupTests.swift` (new).
- `README.md`: Prompt hook becomes Claude Code hooks.
- `CLAUDE.md`: the hook's command line, and the GitCore, heres-cli and ProcessLookup architecture lines.
- `scripts/run_plan.sh`: `HERES_TASK` on each `claude` call.

## Change surface

### The record (GitCore)

```swift
/// A Claude Code session's status as `heres hook` records it: one `<id>.json` per session in the sessions folder.
public struct AgentSession: Sendable, Codable, Equatable {
    public enum State: String, Sendable, Codable { case idle, working, needsYou, done }
    public static let version = 1
    /// How long a record without a process stays live after its last event: 12 hours.
    public static let expiry: TimeInterval

    public let id: String
    public var cwd: String
    /// The top level of the worktree containing `cwd`.
    public var worktree: String
    public var commonDir: String
    public var state: State
    /// When `state` began.
    public var since: Date
    /// The last recorded event.
    public var at: Date
    public var process: SessionProcess?
    public var task: String?
    /// Whether `task` is the session's first prompt rather than `HERES_TASK`.
    public var taskFromPrompt: Bool
}

/// A recorded process: its PID and start time, in microseconds since 1970.
public struct SessionProcess: Sendable, Codable, Equatable, Hashable {
    public let pid: Int32
    public let started: Int64
}

/// The sessions folder's records, and the files that couldn't be read with the reason.
public struct SessionRecords: Sendable, Equatable {
    public let sessions: [AgentSession]
    public let unreadable: [URL: String]
}

extension AgentSession {
    /// `sessions/` beside the state file.
    public static func folder(besides stateFile: URL) -> URL
    /// Whether an id can name a record: 1 to 100 ASCII letters, digits, `-` and `_`.
    public static func isValidID(_ id: String) -> Bool
    /// One session's record, nil when it has none; throws for an unreadable file.
    public static func read(_ id: String, in folder: URL) throws(GitError) -> AgentSession?
    /// Every record in the folder; a missing folder has none.
    public static func readAll(in folder: URL) -> SessionRecords
    /// Writes the record atomically, creating the folder.
    public func write(in folder: URL) throws(GitError)
    /// Removes a session's record; a missing one is no error.
    public static func remove(_ id: String, in folder: URL) throws(GitError)
    /// Live while its process runs, or, without a process, until `expiry` after `at`.
    public func isLive(now: Date, isRunning: (SessionProcess) -> Bool) -> Bool
}
```

- **The file:**
  - It is a JSON object: `version` (1), `id`, `cwd`, `worktree`, `commonDir`, `state`, `since`, `at`, `process` (`{"pid", "started"}` or absent), `task` (absent when none) and `taskFromPrompt`.
  - Times are ISO 8601 UTC with whole seconds, as `SentSelection.at` is written.
  - Reading refuses a version other than 1, an unknown state, a file named other than its `id`, and an invalid `id`. Each error names the file and the field.
- **The folder:** `~/Library/Application Support/io.github.trenchrun.heres/sessions/`. Heres never deletes it at quit, since sessions outlive the app.

### Settings (GitCore)

`AgentSettings` gains three booleans, read and written as the other keys are:

| Key | Default |
|---|---|
| `agentStatus` | `true` |
| `taskDescriptions` | `false` |
| `dockBadge` | `false` |

`SettingsRequest` and the Settings page are unchanged until step 3.

### The process (`ProcessLookup`)

```swift
/// Finds the Claude Code process a hook or MCP server runs under, and whether a recorded process still runs. macOS only.
public enum ProcessLookup {
    /// The nearest ancestor of this process that isn't a shell, with its start time; nil when the walk reaches launchd.
    public static func sessionProcess() -> SessionProcess?
    /// Whether the PID exists with the recorded start time.
    public static func isRunning(_ process: SessionProcess) -> Bool
}

/// A process's parent, short name (`p_comm`) and start time in microseconds.
struct ProcessEntry: Equatable {
    let parent: Int32
    let name: String
    let started: Int64
}

extension ProcessLookup {
    /// The first process at or above `pid` whose name isn't a shell's, through `entry`; nil at PID 1, a missing entry, or after 8 levels.
    static func nearestNonShell(from pid: Int32, entry: (Int32) -> ProcessEntry?) -> SessionProcess?
    /// A process's entry from `sysctl` (`CTL_KERN`, `KERN_PROC`, `KERN_PROC_PID`); nil when it doesn't exist.
    static func entry(_ pid: Int32) -> ProcessEntry?
}

let process = ProcessLookup.nearestNonShell(from: getppid(), entry: ProcessLookup.entry)
```

- **Shells:** `sh`, `bash`, `zsh`, `dash`, `ksh`, `fish`, `tcsh` and `csh`, also with a leading `-` as login shells show.
- **Why the walk:** `sh -c 'heres hook'` execs the command, so the hook's parent is `claude`. A compound command keeps `sh` as the parent (checked with `/bin/sh`, which is bash 3.2 on macOS).
- **Errors:** none are thrown. A process that can't be read counts as not running.

### The hook (CLI)

```swift
/// One Claude Code hook event `heres hook` takes.
struct HookEvent: Equatable {
    enum Kind: Equatable {
        case sessionStart(source: String), userPromptSubmit(prompt: String), preToolUse(tool: String), permissionRequest
        case postToolUse, postToolUseFailure, notification(type: String), stop, sessionEnd
    }
    let kind: Kind
    let session: String
    let cwd: URL
    /// A subagent's `agent_id`; nil in the main conversation.
    let agentID: String?
}

/// The hook's stdout, and a recording failure it reports beside a delivery.
struct HookResult: Equatable {
    let output: String?
    let recordingFailure: CLIError?
}

extension CLI {
    /// Parses Claude Code's hook input; throws naming the field at fault.
    static func hookEvent(_ input: Data) throws(CLIError) -> HookEvent
    /// The state after `kind`, from `current` (nil without a record); nil when the session ends.
    static func nextState(after kind: HookEvent.Kind, agentID: String?, current: AgentSession.State?) -> AgentSession.State?
    /// Records the event in `folder` and returns the session's record; nil when it ended, is outside a work tree, or Agent status is off.
    static func recordStatus(
        _ event: HookEvent, folder: URL, settings: AgentSettings, now: Date, environment: [String: String], process: SessionProcess?,
        repo: (URL) async throws(GitError) -> (root: String, commonDir: String)?
    ) async throws(CLIError) -> AgentSession?
    /// Records the event, then for `UserPromptSubmit` delivers the session's repository's Sends as today.
    static func hookOutput(
        input: Data, fileURL: URL, isAppRunning: Bool, now: Date, settings: AgentSettings = .defaults, environment: [String: String] = [:],
        process: SessionProcess? = nil, repo: (URL) async throws(GitError) -> (root: String, commonDir: String)?
    ) async throws(CLIError) -> HookResult
}
```

- **Input:**
  - Every event needs `hook_event_name`, `session_id` (valid as a record id) and an absolute `cwd`.
  - `SessionStart` needs `source`, `UserPromptSubmit` needs `prompt`, `PreToolUse` needs `tool_name`, and `Notification` needs `notification_type`.
  - `agent_id` is optional.
  - Other events are refused with "expected one of SessionStart, UserPromptSubmit, …".
- **State rules** (`nextState`), in order:
  1. `SessionEnd` → nil.
  2. `SessionStart`: source `compact` → `current` (idle without one); any other source → idle.
  3. `UserPromptSubmit` → working.
  4. `PermissionRequest`, and `PreToolUse` of `AskUserQuestion` → needs you.
  5. `PostToolUse`, `PostToolUseFailure` and `PreToolUse` of any other tool → working. A subagent's event (`agentID` set) while idle or done → `current`.
  6. `Notification` of `idle_prompt` while working → idle. Any other notification → `current`.
  7. `Stop` → done.
- **Recording** (`recordStatus`):
  1. With `agentStatus` off, remove the session's record and return nil.
  2. Read the stored record. When its `cwd` equals the event's, keep its worktree and common dir. Otherwise resolve them with `repo` (`GitClient.open`'s top level and common dir). Outside a work tree, remove the record and return nil.
  3. Apply `nextState`. Nil removes the record.
  4. `since` moves only when the state changes. `at` is `now`. `process` is the current one.
  5. **Task:**
     - When `HERES_TASK` is set and not blank, `task` is its first non-blank line, trimmed and cut to 200 characters with "…", and `taskFromPrompt` is false.
     - Otherwise, with `taskDescriptions` on, a record without a task takes `UserPromptSubmit`'s first non-blank line the same way, and `taskFromPrompt` is true.
     - With `taskDescriptions` off, a prompt task is dropped.
  6. Write only when the record differs from the stored one in anything but `at`, or the stored `at` is 60 seconds or more before `now`.
- **Delivery:**
  - The Send delivery runs only for `UserPromptSubmit`. It keeps today's rules: Heres running, `promptHook` on, and Sends from any worktree of the session's repository.
  - It reuses the record's common dir when there is one.
  - A recording failure doesn't stop it: `HookResult` carries both.
- **Exit codes** in `CLI.run`:
  - 0 with the output printed when there is one, and a recording failure written to stderr.
  - 1 when the recording failed and nothing was delivered, or when the input or settings can't be read.
  - Other events print nothing.

### Docs and scripts

- **The help:** "heres hook is a Claude Code hook for the events the README lists. It records the session's status for Heres. On UserPromptSubmit, it also adds a selection or review sent from Heres for the session's repository to the prompt."
- **README, Claude Code hooks:**
  - The hooks record each session's status for Heres. `UserPromptSubmit` also delivers Sends, as Prompt hook described.
  - The JSON to merge has an entry running `heres hook` for each event in the summary's table, with the matchers `AskUserQuestion` (`PreToolUse`) and `idle_prompt` (`Notification`).
  - Run `heres hook` directly, in shell or exec form: a wrapper program that isn't a shell hides the session's process.
  - `HERES_TASK` in the environment `claude` starts with names the session's task.
- **`scripts/run_plan.sh`:** each `claude` call in `call()` runs with `HERES_TASK="$id step $n/$last: $title"`.
- **`CLAUDE.md`:**
  - The hook's command line: the Claude Code hook that records each session's status and, on `UserPromptSubmit`, adds a Send or a Send Review for the session's repository to the prompt.
  - GitCore also reads and writes the agent session records.
  - `heres hook` records sessions' statuses.
  - A `Sources/ProcessLookup` line: the macOS-only lookup of a hook's or server's Claude Code process and whether a recorded process runs.

## Verification

- **`swift test --filter AgentSessionTests`:**
  - A record round-trips through its file.
  - Reads refuse a wrong version, an unknown state, an invalid or mismatched id, each naming the field.
  - `readAll` lists an unreadable file with its reason beside the good records, and a missing folder gives none.
  - Removing a missing record is no error.
  - `isLive`: with a process, as `isRunning` says; without one, live at 11 h 59 min after `at`, gone at 12 h.
- **`swift test --filter AgentSettingsTests`:** the three keys' defaults, read and write, and a non-boolean refused naming the key.
- **`swift test --filter ProcessLookupTests`:**
  - `nearestNonShell` on fake tables:
    - a hook whose parent is `claude`;
    - `sh`, then `claude`;
    - `-zsh`, then `bash`, then `claude`;
    - a chain of shells reaching PID 1 gives nil;
    - a missing entry gives nil.
  - `isRunning`:
    - a spawned `/bin/sleep` runs;
    - it no longer runs once terminated and waited for;
    - the same PID with another start time doesn't run.
- **`swift test --filter HookTests`,** on temporary folders, with stub `repo` lookups and processes:
  - Each event parses, and missing or mistyped fields, unknown events and a relative `cwd` are refused, naming the field.
  - `nextState` follows every rule, table-driven, the subagent and `compact` cases included.
  - Records:
    - created at the first event;
    - `since` kept while the state holds;
    - no write within 60 seconds of an unchanged state, and a write at 60 seconds or on a change;
    - `repo` not called while `cwd` is unchanged, and called when it changes;
    - outside a work tree, the stored record removed;
    - `SessionEnd` removes it;
    - with Agent status off, nothing written and the stored record removed.
  - Tasks:
    - `HERES_TASK` sets the task, cut at 200 characters, and overrides a prompt;
    - the first prompt is kept only with `taskDescriptions` on, and dropped once it's off.
  - Delivery:
    - every existing case still passes with `session_id` added;
    - an unwritable sessions folder still delivers a pending Send and reports the recording failure.
- **The suites:** `swift test` and `node --test 'web/test/**/*.test.js'`.
- **Timing:** `swift build`, then time `.build/debug/heres-cli hook` on a `PostToolUse` input with an unchanged `cwd`. Report the time.
- **Headless check, asked first (it runs a Claude Code session):**
  1. Make a scratch git repo in the scratchpad.
  2. Write a scratch settings file with the README's entries, each running `.build/debug/heres-cli hook` by absolute path.
  3. Run `claude -p --model haiku --settings <file> "Run git status, then say done"` in it.
  4. Watch `sessions/` while it runs and after. The record:
     - goes idle, working and done;
     - names the scratch repo's top level and the `claude` process;
     - is gone when the session ends. If `SessionEnd` doesn't fire in `-p`, the record stays, but `ProcessLookup.isRunning` says its process has stopped.
  5. Report whether `Stop` and `SessionEnd` fired in `-p`.

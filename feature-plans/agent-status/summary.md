# Agent status — plan summary

## Goal

Each worktree shows what its Claude Code session is doing: idle, working, needs you, or done, with its task when one is known. A Send or Send Review reaches the session working in the worktree it was sent from.

## Scope

- **Recording.** `heres hook` takes these Claude Code hook events, in addition to `UserPromptSubmit`, and records the session's status:

  | Event | Matcher in the README | State |
  |---|---|---|
  | `SessionStart` | — | idle; `source` `compact` keeps the state |
  | `UserPromptSubmit` | — | working, then the Send delivery as today |
  | `PreToolUse` | `AskUserQuestion` | needs you for `AskUserQuestion`; any other tool as `PostToolUse` |
  | `PermissionRequest` | — | needs you |
  | `PostToolUse`, `PostToolUseFailure` | — | working; a subagent's event (`agent_id` present) leaves idle and done as they are |
  | `Notification` | `idle_prompt` | idle when working; other types change nothing |
  | `Stop` | — | done |
  | `SessionEnd` | — | the session's record is removed |

  - The hook prints nothing for these events and exits 0. A failure exits 1, which Claude Code treats as a non-blocking error.
  - **Where:** one file per session, `sessions/<session_id>.json`, in Heres' Application Support folder. It holds the session's `cwd`, its worktree's top level and common dir, the state, when the state began (`since`), the last recorded event (`at`), the Claude Code process, and the task. Each session writes only its own file, atomically, so no lock is needed.
  - **Which worktree:** the worktree containing the event's `cwd`, which follows the session into worktrees and through `cd`. git resolves it only when `cwd` changes. A session outside a work tree has no record.
  - **Writes:** a write happens when anything but `at` changes, or when `at` is 60 seconds or more old. Recording doesn't need Heres to be running, so Heres shows the current statuses when it starts.
- **Gone sessions.**
  - The hook records the Claude Code process: the nearest ancestor that isn't a shell, with its PID and start time. A session is gone once that process exits or its PID is reused.
  - A record without a process expires 12 hours after its last event.
  - The process lookup is a small macOS-only target, `ProcessLookup`, since GitCore stays portable.
- **Task.** The record's `task` is one line of at most 200 characters:
  - `HERES_TASK` in the session's environment, which hooks inherit, whenever it is set. `scripts/run_plan.sh` sets it to `<feature-id> step <n>/<last>: <title>`.
  - Otherwise, with the Task descriptions setting on, the session's first prompt. Turned off, Heres hides prompt tasks at once, and the hook drops them at the session's next event.
- **Routing.**
  - **The hook** takes a Send or Send Review from a page in its own session's worktree. It takes one from another worktree of the repository only when no live session works in that worktree.
  - **`heres mcp`** finds its session's record by its own Claude Code process, and so follows the session into the worktree it works in. It notifies of a Send from that worktree, or from any worktree of the repository where no live session works. A server without a record uses its project folder's worktree, as today.
  - The waits (`heres selection --wait`, `heres review --wait`) and `heres review` are unchanged: an agent waiting was asked to.
  - With Agent status off, the hook and push route as today.
- **The page.**
  - **The toolbar's status,** after the worktree switcher, shows the shown worktree's session: its state and how long it has been in it, such as "Needs you · 4 min". It appends how many other worktrees need you. Its tooltip gives the task, the times, and the number of sessions when there are several.
  - **The worktree switcher's options** end with their worktree's state.
  - With several sessions in one worktree, the most urgent shows: needs you, then working, done and idle.
  - The status is hidden when nothing in the repository's worktrees has a session to show, or when Agent status is off.
- **The app.**
  - It watches the sessions folder, checks the recorded processes every 5 seconds, and deletes the records of gone sessions and unreadable records.
  - It tells each window's pages when their repository's statuses change.
  - **Dock badge,** off by default: the Dock icon shows how many sessions need you.
- **Settings.** An Agent status section with three switches, none of which costs an agent's context:

  | Setting | Key | Default | Off |
  |---|---|---|---|
  | Agent status | `agentStatus` | on | The hook records nothing, Heres shows no statuses and deletes the records, and Sends route as today |
  | Task descriptions | `taskDescriptions` | off | No prompt is kept. `HERES_TASK` still applies |
  | Dock badge | `dockBadge` | off | No badge |

- **Docs:**
  - The README's Prompt hook section becomes Claude Code hooks, with every entry above. The README also gains an Agent status section and its Settings rows, and rewords the hook, push and routing.
  - The skill's `mcp.md` rewords which Sends are pushed.
  - `CLAUDE.md` changes the hook's command line, the architecture lines and the new target. Approving this plan approves the `CLAUDE.md` edits its steps list.

## Out of scope

- `worktree-overview`'s rows and `heres worktrees`. Statuses in the CLI's output or an MCP tool.
- Status marks on the graph's worktree labels, and clicking a status to switch worktrees.
- macOS notifications.
- Agents other than Claude Code.
- MCP elicitation dialogs, and `permission_prompt` notifications, as "needs you" sources. `PermissionRequest` already covers permission prompts, without the notification's six-second delay.
- A state for a session paused on background tasks after `Stop`: it shows done.
- Routing for the waits and `heres review`.
- The plugin's `hooks.json`, which is `agent-plugin`'s.
- Linking commits to sessions (`agent-sessions`).
- Statuses of repositories without a window, apart from the Dock badge's count.

## Approach

1. **The record and its state machine.**
   - GitCore holds `AgentSession`: the record, the session folder's reading and writing, and liveness given a process check. It is portable Foundation code, as `AgentSettings` is.
   - The hook parses the event and applies the state rules in the table above, as a pure function the tests drive.
2. **The process.**
   - `ProcessLookup` walks up from the hook's parent with `sysctl` (`KERN_PROC_PID`), past shells, since shell-form hooks run `sh -c`, which may or may not exec the command.
   - It records the first ancestor that isn't a shell, with its start time.
   - The MCP server makes the same walk, to find its own session. A stdio server is a child of the `claude` process (checked: this session's `heres mcp` has `claude` as its parent).
3. **Routing** adds one input to the hook's and the server's existing filters: the live sessions' worktrees.
4. **The page** asks for its repository's sessions with a new `agentStatus` request when the app sends an `agentStatus` event. A pure module turns them into the toolbar's text and the switcher's labels. Mock mode replays sessions for the scripted fixture's worktrees.
5. **The app.** An `AgentStatusStore`:
   - keeps the live sessions;
   - answers the pages' requests;
   - sends the events;
   - sets the Dock badge.

   `SettingsBridge` applies the switches as they change.

## Dependencies

- No new packages, tools or git commands. The hook runs the `rev-parse` calls `GitClient.open` already makes, only when a session's `cwd` changes.
- A new internal target, `ProcessLookup`, for macOS only (Darwin `sysctl`). Heres and `heres-cli` depend on it, and `CLITests` tests it.
- Unchanged: Swift 6.1.2 (tools 6.0, Swift 6 language mode), macOS 14, Node 24, git ≥ 2.36 at runtime.
- Claude Code 2.1.336, the installed version, from code.claude.com/docs `hooks` and `worktrees`:
  - Hook input carries `session_id`, `cwd` and `hook_event_name`. A subagent's tool events add `agent_id`.
  - `cwd` is the worktree's root after `EnterWorktree` or `--worktree`, and moves with `cd`. `CLAUDE_PROJECT_DIR` stays at the project root.
  - `SessionStart.source`: `startup`, `resume`, `clear`, `compact`, `fork`. `Notification.notification_type` includes `idle_prompt`, sent about 60 seconds after Claude finishes responding with no typing since. `Stop` doesn't run on a user interrupt.
  - Plain stdout on exit 0 enters the context only for `SessionStart` and `UserPromptSubmit` (among the events used here). Exit 2 blocks `Stop`, `PreToolUse` and `UserPromptSubmit`. Any other code is a non-blocking error.
  - Shell-form hooks run `sh -c` on macOS, and a hook inherits Claude Code's environment.
  - `SessionEnd` hooks share a 1.5-second budget. `PermissionRequest` runs the moment permission is asked, and an empty output leaves the decision to the user.
  - Hooks run in `claude -p` unless `--bare`. A `PermissionRequest` there with no approver is denied.
  - A stdio MCP server gets `CLAUDE_PROJECT_DIR` but no session id.

## Open questions and defaults

| Question | Default, and why | What would change it |
|---|---|---|
| A user interrupt (Esc) | The state stays working until `idle_prompt`, if Claude Code sends it after an interrupt, or until the next event. The toolbar's duration shows how long it has been. Claude Code has no event for an interrupt | An interrupt event |
| A hook wrapped in a program that isn't a shell | Its process exits at once, so the session looks gone. The README says to run `heres hook` directly | A user who needs a wrapper |
| `PermissionRequest` in a headless run | Shows needs you until the session's next tool event or `Stop`, since the request is denied at once | — |
| Several sessions in one Claude Code process | Each record carries the same process. The MCP server follows the most recent record | Claude Code documenting background sessions' processes |
| `Stop` with background tasks still running | Done. A long-running monitor would otherwise keep a waiting session working | — |
| A session id Heres can't use as a file name | Refused, with an error naming it. Ids are 1 to 100 letters, digits, `-` and `_` (Claude Code's are UUIDs) | — |
| Several sessions in one worktree | The most urgent state shows, and the tooltip counts the sessions | — |
| An unreadable record | The app logs it once and deletes it, and routing ignores it. The session's next event writes a new one | — |
| A recorded worktree that's no longer listed | Not shown. Its record goes when its process does | — |
| Whether the Dock badge counts done sessions | No. Only needs you: done waits for the user without blocking work | — |

## Risk and rollback

- **Blast radius:**
  - `heres hook`, which now runs on every tool call;
  - the Send routing in the hook and `heres mcp`;
  - the toolbar and the switcher's labels;
  - three settings keys;
  - a new folder in Application Support.
- **Read-only guarantee:** unchanged. The hook's only git commands are `GitClient.open`'s `rev-parse` calls. Records, settings and the badge write only to Heres' Application Support folder and the Dock.
- **What could break:**
  - **Session latency:** each tool call runs `heres hook`. The installed CLI starts in under 10 ms (`heres --help`), and the hook runs git only when `cwd` changes. Step 1 times a recorded event. The entries are synchronous, so a session's events are recorded in order. `async` hooks could record a `PostToolUse` after the `Stop` that followed it.
  - **A failing hook** shows Claude Code's non-blocking error notice on each event. A Send the hook took is still delivered when only the recording failed.
  - **Routing:** a Send from a worktree whose session isn't the one prompting now waits for that session. A wrong liveness answer, such as a reused PID within the same start second, could hold a Send back from the fallback. Turning Agent status off restores today's routing.
  - **Privacy:** prompts are kept only with Task descriptions on, only until the session ends, and only in Application Support.
  - **Stored state:** `sessions/` is new. Older readers ignore the three new settings keys.
- **Rollback:**
  - Revert the steps' commits.
  - Delete `sessions/` from `~/Library/Application Support/io.github.trenchrun.heres/`.
  - Remove the added hook entries from Claude Code's settings. A reverted `heres hook` rejects their events with a non-blocking error.

## Step index

Expected size: about 2,600 lines including tests.

| # | Step | Depends on | Verified by |
|---|---|---|---|
| 1 | Recording: `AgentSession` and its folder, the three settings keys in `AgentSettings`, `ProcessLookup`, `heres hook`'s new events and state rules, the task from `HERES_TASK` and the first prompt; help, README's Claude Code hooks, `CLAUDE.md`, `run_plan.sh` | — | `swift test` (records read, written and refused; liveness with and without a process; each event's state and write throttling; tasks; the ancestor walk past shells on a fake process table; `isRunning` on a live and an exited process; nothing recorded with Agent status off); a `claude -p` session in a scratch repo, asked first, with the hook entries in a scratch `--settings` file: its record goes idle, working and done, names the `claude` process, and is removed at the end, or left with a process that no longer runs if `SessionEnd` doesn't fire in `-p`; the time of a recorded event |
| 2 | Routing: the hook prefers the Send's worktree and falls back when no live session works there; `heres mcp` follows its session's worktree by process and falls back to the repository; README, `mcp.md` and the push row's wording | 1 | `swift test` (the hook's and the channel's cases: same worktree, another worktree with and without a live session, a gone session, Agent status off, a server with and without a record; the skill's caps); launch, asked first: sessions in two worktrees, each Send reaching the session in its worktree, and a Send from a worktree without a session reaching the other |
| 3 | The page in mock mode: the statuses' pure module, the toolbar's status and the switcher's labels, the `agentStatus` mock kind and `?sessions`; the Agent status settings section in `SettingsRequest` and the Settings page, and the regenerated fixture | 1 | `node --test` (parsing and rejections, urgency, durations, the toolbar's text and tooltip, the labels, the settings rows); `swift test` (`SettingsRequest`); `swift run make-fixtures`; mock-mode review of each state, others needing you, statuses off, and the settings section |
| 4 | The app: `AgentStatusStore` (watching, liveness, cleanup), the `agentStatus` request and event, the Dock badge, and `SettingsBridge` applying the switches; README's Agent status section and `CLAUDE.md` | 1, 3 | `swift test` (the store on a temporary folder: live and gone sessions, unreadable records, per-repository replies, hidden prompt tasks, badge count; `agentStatus` decoding; the settings side effects); launch, asked first: statuses following an interactive session through a permission prompt, `AskUserQuestion`, `Stop` and exit; the Dock badge; turning Agent status off |

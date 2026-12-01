# Selection handoff — plan summary

## Goal

The user hands the selection to the agent instead of waiting to be asked: a Send command in Heres, a `heres selection --wait` call that returns on it, and a Claude Code prompt hook that adds a Send to the next prompt.

## Scope

- **Send:** Edit ▸ Send Selection to Agent (⌘↩) sends the key window's selection: commit, compared parent, file and selected lines, as `heres selection` reports them. It sits in its own group after Cut, Copy, Paste and Select All.
  - It sends what the window shows when pressed, including lines selected in the last 300 ms, which the page hasn't reported yet.
  - The notice says "Selection sent to your agent." until the selection changes or another notice replaces it.
  - With no commit selected, it sends nothing and says "Select a commit to send it to your agent."
  - A failed write says "Your selection couldn't be sent: <reason>".
  - A window keeps its latest Send until another Send replaces it, the window closes or Heres quits.
- **Delivery:** each Send reaches one agent, the first to take it:
  - a waiting `heres selection --wait`;
  - or the next prompt in a Claude Code session working in the same repository.

  A Send no prompt has taken expires after 30 minutes.
- **`heres selection --wait [--timeout <seconds>]`:**
  - Blocks until a window sends after the call starts, takes that Send and prints `{"version": 1, "windows": [<that window as sent>]}`, in `heres selection`'s format.
  - After the timeout it exits 3 with "No selection was sent within <n> seconds." The timeout is 600 seconds by default, and 1 to 3600. `--timeout` requires `--wait`.
  - Exits 1 when Heres isn't running, or quits or crashes while it waits.
- **Printed size:** `heres selection` and `--wait` print compact JSON of at most 25,000 characters, which keeps it under Claude Code's default Bash output limit of 30,000.
  - Lines past the budget are left out, starting from the end of the least recently focused window, and that window's `truncated` is set.
  - The state file still holds up to 400 lines per window.
- **`heres hook`:** a Claude Code `UserPromptSubmit` command hook. It reads the hook's input on stdin. When a window of the session's repository has a Send at most 30 minutes old that nobody has taken, it takes it and prints it as the prompt's `additionalContext`, trimmed to fit Claude Code's limit.
  - The session's repository is the one containing the input's `cwd`, which follows the session's `cd`. Windows match it in any of its worktrees, through git's common dir.
  - It prints nothing when Heres isn't running, the folder isn't in a work tree, or nothing is pending.
  - Other failures exit 1, which Claude Code shows as a non-blocking hook error. It never exits 2, which blocks the prompt.
- **Hook setup:** by hand. The README shows the entry to add to `~/.claude/settings.json`, or to `$CLAUDE_CONFIG_DIR/settings.json`.
- **Skill:** gains `--wait`, and says that a selection the user sent may already be in the prompt's context.
- **Docs:** README and `CLAUDE.md` commands.

## Out of scope

- Adding selections the user didn't send to prompts: the skill reads `heres selection` when the user refers to what they're looking at.
- Installing the hook by script: `agent-plugin` packages it.
- Pushing a Send into a session without a waiting call or a prompt: `mcp-server`.
- Showing in Heres whether a Send was taken, or that something waits for one. The notice is the same either way.
- Choosing which of several sessions in a repository receives a Send: the first to take it does.
- Pending Sends in `heres selection`: it prints the current selection only.

## Approach

1. **State file.** `selection.json` stays version 1, since readers ignore keys they don't know (`Sources/GitCore/BridgeRequest.swift:62-79`, `Sources/GitCore/SelectionSnapshot.swift:52-55`).
   - Each window gains `commonDir`.
   - While the window has a Send, it also gains `sent`, a UUID `id`, an ISO 8601 UTC time `at` and the report's fields.
   - The app writes both. What the CLI prints leaves them out.
2. **Delivered markers.**
   - A Send is taken by creating the empty file `delivered/<id>` beside the state file with `O_CREAT | O_EXCL`. Only the call that creates it delivers the Send, so each Send is delivered once across processes.
   - The app removes the folder at launch and at quit, when it resets and deletes the state file.
3. **App and page.**
   - The menu command sends the page a `sendSelection` command event.
   - The page sends its current report in a `sendSelection` bridge request, shaped like `setSelection`, without waiting for the report's 300 ms debounce (`web/js/main.js:438-442`).
   - `SelectionStore.send` keeps the report as the window's selection and as its Send, in one write.
4. **`--wait`.**
   - It watches the state folder with a kqueue `DispatchSource`. A scratchpad experiment showed that it fires on each of the app's atomic rewrites and on the file's deletion.
   - It also checks once a second that Heres is still running, which catches a crash.
   - It ignores Sends that are already in the file when it starts.
5. **Printed size.**
   - Measured in the scratchpad: today's pretty output passes 30,000 characters at about 200 lines of 30-character code. Compact output still reaches 30,000 at 400 such lines, and 38,000 with 50-character lines.
   - Sorted keys print `parent`, `repo` and `truncated` after `lines`, so a cut at the end loses exactly what the agent needs to read the rest with git.
   - So the output is both compact and budgeted. GitCore's `SelectionSnapshot.json(within:)` encodes a snapshot within a character limit, trimming windows with `SelectionReport.prefix(lines:)`. The CLI uses 25,000 characters; the hook uses the same encoding with 9,000.
6. **`heres hook`.**
   - It answers with `{"hookSpecificOutput": {"hookEventName": "UserPromptSubmit", "additionalContext": "…"}}`, not plain stdout: Claude Code parses stdout that looks like JSON as hook output.
   - It runs git, through the existing `GitClient.open`, only when an untaken Send at most 30 minutes old exists.
   - The context is one introductory line and the compact snapshot JSON, at most 9,000 characters. Claude Code caps it at 10,000 and replaces longer context with a 2,000-character preview.

**Claude Code facts** this relies on, from code.claude.com/docs (`hooks`, `tools-reference`, `env-vars`), checked with Claude Code 2.1.333:
- **Hook input.** `UserPromptSubmit` input has `session_id`, `transcript_path`, `cwd`, `permission_mode`, `hook_event_name` and `prompt`. `cwd` follows `cd` and entering a worktree.
- **Hook config.** The event takes no matcher, and its command hooks time out after 30 seconds. `/hooks` only lists hooks, so they are added in a settings file.
- **Exit codes.** Exit 1 shows a "hook error" notice and the prompt goes ahead. Exit 2 blocks the prompt.
- **Long Bash calls.** A foreground Bash command that passes its timeout (2 minutes by default) moves to the background. Interactive sessions put no time limit on background commands. That is why `--wait` has its own default timeout: otherwise a forgotten wait would take a later Send meant for a prompt.

## Dependencies

None new. Swift 6.1.2, Node 24, git ≥ 2.31 at runtime (unchanged), macOS 14. Claude Code's `UserPromptSubmit` hook with `additionalContext`, as documented for 2.1.333.

## Open questions and defaults

| Question | Default, and why | What would change it |
|---|---|---|
| `--wait`'s default timeout | 600 seconds, the Bash tool's maximum foreground timeout. That is long enough to browse for lines, and short enough that a forgotten wait ends | Users needing longer: they pass `--timeout` |
| Which windows `--wait` takes a Send from | Any window. Waiting is an explicit request, and it works whichever worktree the user browses | Several agents waiting at once: add `--wait [path]` |
| Sends already pending when `--wait` starts | Ignored: it waits for the next Send. A pending Send reaches the next prompt through the hook | Users pressing Send before asking the agent to wait |
| Several windows of one repository with untaken Sends | The hook delivers them all, in the file's window order (most recently focused first) | — |
| The printed budget and format | 25,000 characters, compact on one line. That leaves room under the 30,000-character default. Agents are the main readers, and the keys and values don't change, so the skill's field descriptions still hold | Claude Code changing its default; agents with smaller limits |
| The hook's context budget | 9,000 characters. When the JSON is over, it drops lines from the end of the last window and sets that window's `truncated`. The agent reads the rest with git, as the skill already says | Claude Code changing its 10,000-character cap |
| Turns Claude Code starts by itself (background task reports, scheduled tasks) | They fire `UserPromptSubmit`, so they also take a pending Send. The Send still reaches that session | Sends landing in turns the user didn't start |
| The hook command's path | `heres hook`, which needs `heres` on the PATH Claude Code runs with. The README says so | — |

## Risk and rollback

- **Read-only guarantee:** unchanged. No git command is added. The hook runs `GitClient.open`'s existing `rev-parse` commands.
- **New writes, all in Heres' Application Support folder:**
  - The app writes `commonDir` and `sent` into the state file, and removes `delivered/`.
  - The `heres` command creates empty marker files in `delivered/`. It is the first time the command writes a file.
- **Version skew:** the state file stays version 1.
  - An older CLI ignores the new keys.
  - With an older app, `--wait` times out and the hook prints nothing, since that app has no Send.
  - An older CLI runs `heres hook` as an open of a folder named `hook`, which fails with exit 1: a visible, non-blocking hook error.
- **Prompts:** the hook never blocks one.
  - It exits 1, never 2, on a failure, including misconfigured arguments.
  - It runs git only while a Send is pending, well inside the 30-second hook timeout.
- **Output format:** `heres selection` prints compact JSON instead of pretty-printed JSON, with the same keys and values. Agents and the skill are unaffected. Anything that compares the text would see the change.
- **Context:** a Send adds at most 9,000 characters to one prompt.
- **Privacy:** a Send holds the same code snippets as today's selection file, in the same file, which is deleted at quit.
- **⌘↩ with the web view focused:** menu shortcuts already reach the menu through the WKWebView (⌘R, ⌘D). Step 1 checks ⌘↩ at launch with focus in the log, the diff and the search field. If the page swallows it, the step stops for a decision.
- **Rollback:**
  - Revert the steps' commits, and remove the hook entry from `settings.json`.
  - Nothing needs migrating. A reverted app leaves `delivered/` and its empty files in Application Support, where they do nothing.

## Step index

Expected size: about 950 lines including tests.

| # | Step | Depends on | Verified by |
|---|---|---|---|
| 1 | Send in the app and the page: `commonDir` and `sent` in the state file, the `sendSelection` request and event, `SelectionStore.send`, removing `delivered/`, the menu command, the page's notices, the mock bridge, `heres selection` printing without the new keys | — | `swift test` (snapshot coding and old files, request decoding, store sends, printed output); `node --test` (mock `sendSelection`); mock-mode review in Safari; launches, asked first: ⌘↩ from the log, the diff and the search field, then the state file |
| 2 | `heres selection --wait` and the printed size: parsing and `--timeout`, taking Sends with delivered markers, watching the state folder, exit 3, compact output within a budget (`prefix(lines:)`), help, skill and docs | 1 | `swift test` (parsing, taking a Send once, the wait's cases on a temporary folder, budgeted encoding, compact printing); launches, asked first: a Send returns the wait, quitting Heres ends it, a short timeout exits 3, a large selection prints within budget |
| 3 | `heres hook`: input, matching by common dir, the 30-minute expiry, the 9,000-character budget, the hook's JSON and exit codes; a worktree helper in RepoBuilder; skill, README hook setup, `CLAUDE.md` | 2 | `swift test` (hook cases, a linked worktree's common dir on real git); launch, asked first: a Send, then the built command fed a hook input prints it once; hook entry added by the user and tried in a session |

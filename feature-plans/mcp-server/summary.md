# MCP server — plan summary

## Goal

`heres mcp` runs Heres' agent integration as a Model Context Protocol server over stdio. Any MCP client, such as Claude Code, Cursor or Codex, uses Heres through typed tools: open, link, notes, the selection and reviews. A Claude Code session that loads the server as a channel also receives a notice the moment the user presses Send (⌘↩) or Send Review (⇧⌘↩), without a waiting call or a prompt.

## Scope

- **`heres mcp`** is a new subcommand of the CLI binary (`Contents/Helpers/heres`). It takes no arguments and serves one client on stdin and stdout until stdin closes.
- **Protocol:**
  - The server uses the `initialize` handshake of MCP revisions 2025-11-25 and 2025-06-18:
    - `initialize` gets the client's revision back when it is one of those two, and 2025-11-25 otherwise.
    - `server/discover`, the 2026-07-28 probe, gets `-32601` (method not found), so dual-era clients fall back to `initialize`. Claude Code doesn't register a channel server that connects on 2026-07-28.
  - The server answers `ping`, `tools/list`, `tools/call`, `resources/list`, `resources/read` and `resources/templates/list`.
  - `notifications/cancelled` stops a running call, which then gets no response.
  - **Framing:** one JSON-RPC message per line, split on LF bytes only, since a JSON string may hold a raw U+2028 and `AsyncLineSequence` splits on it. Batches are refused.
  - **Logs:** go to stderr only. stdout carries only protocol messages.
- **Which repo:**
  - Each tool that works in a repository takes an optional `repo`, a folder in it.
  - Without one, the folder is `CLAUDE_PROJECT_DIR`, which Claude Code sets for the servers it starts, or else the server's working directory.
  - `file` is a path relative to the repo's top level, as in a note.
- **Tools.** They mirror the CLI and check their arguments as the CLI does, through GitCore and the same decoding. Mistakes name the argument, such as `targets[1].lines`.

  | Tool | Mirrors | Arguments | Returns |
  |---|---|---|---|
  | `open` | `heres`, `heres diff` | `repo`; a place: `commit`, `uncommitted`, `base`, `mergeBase`, as a note's; `file`, `lines`, `side`; `background` | a confirmation, and any merge-base warning |
  | `link` | `heres link`, `heres link diff` | `repo`; `targets`: 1 to 100 places, without `uncommitted` | the URLs, one per line, in order |
  | `show_notes` | `heres notes` | `repo`, `background`, and the note set: `title`, `notes` | a confirmation and warnings |
  | `read_selection` | `heres selection` | none | `heres selection`'s JSON, within 25,000 characters |
  | `wait_for_selection` | `heres selection --wait` | `timeout`: 1 to 3600 seconds, 600 by default | the Send, as the wait prints it |
  | `read_reviews` | `heres review` | `repo` | `heres review`'s JSON; takes the printed reviews' Sends |
  | `wait_for_review` | `heres review --wait` | `repo`, `timeout` | the Send Review, as the wait prints it |
  | `reply_to_review` | `heres review reply` | `review`, `replies` | a confirmation |
  | `take_send` | the hook's delivery | `id` | the Send or Send Review a channel notice names |

  - A place without `commit` or `uncommitted` is the repository itself, as `heres [path]` opens it.
  - **Errors:** what the CLI exits 1, 2 or 3 for is a tool result with `isError`, holding the CLI's message without its `heres:` prefix. An unknown tool, or `arguments` that aren't an object, is a JSON-RPC error `-32602`.
- **Waits:**
  - `wait_for_selection` and `wait_for_review` take only Sends made after the call starts, as the CLI's waits do.
  - A cancelled call takes nothing. So does a call still running when stdin closes.
  - When the request carries a `progressToken`, the wait sends `notifications/progress` every 60 seconds, so that Claude Code's 30-minute idle timeout for stdio doesn't end it.
  - Claude Code moves an MCP call still running after 2 minutes to the background, so a wait doesn't block the session.
- **Resource `heres://selection`:**
  - `resources/read` returns the selection as `read_selection` does, as `application/json`.
  - It has no subscriptions or list changes, and `resources/templates/list` is empty.
  - In Claude Code, `@heres:heres://selection` attaches it to a prompt.
- **Push** through Claude Code channels:
  - The server declares the `claude/channel` capability.
  - After `notifications/initialized`, it watches the state file. Each Send and Send Review gets one `notifications/claude/channel` notice when:
    - it was made after the server started, by its time;
    - it comes from a window of the server's repository, in any of its worktrees, matched by git common dir as the hook matches;
    - and it isn't taken yet.
  - **The notice** says what was sent, from which window and with how many comments, and gives the Send's id: "call `take_send` with id … to read it." `meta` carries `kind` (`selection` or `review`), `id` and `repo`.
  - **The notice takes nothing.** `take_send` takes the Send through its delivered marker and returns it as the CLI's waits print it. A session that didn't load the server as a channel drops the notice, and the Send stays for the hook, a wait or `read_reviews`. Every session in the repository is notified, and the first to call `take_send` gets the Send. The others are told it was taken.
- **Instructions:** the `initialize` result's `instructions`, under 2,000 characters, tell a client without the skill what Heres is and when to use each tool. That is:
  - links unprompted;
  - opens and notes only when asked;
  - the selection when the user refers to it;
  - what a channel notice means;
  - and fixing a review, replying to each comment.
- **`heres hook` and the CLI's waits stay.** Channels are a research preview that a custom server enters only with a development flag on each interactive launch.
- **Docs:**
  - The README gains an MCP server section:
    - registering the server: `claude mcp add --scope user heres -- heres mcp`, or another client's stdio config;
    - the tools and the resource;
    - and push with `claude --dangerously-load-development-channels server:heres`.
  - `CLAUDE.md` gains the command and the architecture line. Approving this plan approves the `CLAUDE.md` edits its steps list.
  - The skill gains how its commands map to the MCP tools when they are connected, and what a channel notice from Heres asks.

## Out of scope

- Revision 2026-07-28: stateless requests and `server/discover`. Claude Code wouldn't register a channel on it, and clients that speak only that revision can't connect.
- HTTP transports.
- Resource subscriptions and list changes, and the tasks extension.
- `outputSchema` and `structuredContent`: results are the CLI's JSON as text, which every client reads.
- Prompts and slash commands, such as `/heres-review`; packaging the server, skill and hook as a plugin; and a marketplace listing. These belong to `agent-plugin`.
- Claude Code's permission relay (`claude/channel/permission`): anyone who can send into a channel could approve tool use.
- `roots/list`: `CLAUDE_PROJECT_DIR` and `repo` name the repository.
- Mirroring `heres hook`, which is Claude Code's prompt hook.
- Git queries (decided against in the backlog).
- Choosing one session among several in a repository: the first to take a Send gets it.

## Approach

1. **Shared operations.** The tools call the CLI's own functions, so their checks, messages and output match the commands'.
   - The functions that print the selection, a Send and reviews already write to a stream, which the server gives a string.
   - `heres notes` and `heres review reply` split decoding their input from handing it over. The tools decode their `arguments` with the same functions.
   - Note places are decoded into a `PlaceInput` (place, file and lines), which notes, `open` and `link` share. A `PlaceResolver`, made from `resolveNotes`' caches, resolves them.
   - Warnings are passed to a closure: the CLI prints them, and the server adds them to the result.
2. **The server** is in the CLI target, so it reuses the CLI's checks, its handoff to the app and its delivered markers, and ships in the same binary.
   - `MCPServer` reads framed lines, dispatches requests, runs each tool call in its own task keyed by request id, and writes each message as one line through a single writer.
   - An `MCPEnvironment` holds:
     - the default folder;
     - the state file;
     - whether Heres is running;
     - the handoff to the app;
     - the progress interval.

     Tests replace it.
3. **Waits** gain cancellation: `waitToTake` checks for it before each take and returns without taking.
4. **Push.** A pure function picks the notices for a snapshot, from four inputs: the server's common dir, the time it started, the ids known and the delivered markers. The watcher runs it on each change of the state folder, as the wait does, and on a 2-second poll.

## Dependencies

- No new packages, tools or git commands.
- Swift 6.1.2, macOS 14, git ≥ 2.31 at runtime (unchanged).
- Node 24.9 checks the stdio smoke test's output; it already runs the web tests.
- `CLITests` gains a dependency on the repo's own `RepoBuilder` target, so the tools' tests resolve places in temporary repos.
- MCP revisions 2025-11-25 and 2025-06-18 (modelcontextprotocol.io/specification). The 2026-07-28 revision replaced the handshake with `server/discover`. A dual-era client probes for it and falls back to `initialize` on any error that isn't a modern one.
- Claude Code 2.1.335, the installed version, from code.claude.com/docs `mcp` and `channels-reference`:
  - Channels have been a research preview since 2.1.80. The capability is `experimental["claude/channel"]: {}`, and the notice is `notifications/claude/channel` with `content` and string `meta` (keys of letters, digits and underscores).
  - A custom server is a channel only in an interactive session launched with `--dangerously-load-development-channels server:<name>`.
  - Events are dropped silently otherwise, and are never acknowledged.
  - A channel server that negotiates 2026-07-28 isn't registered.
  - `CLAUDE_PROJECT_DIR` is set in a stdio server's environment, and its working directory isn't documented.
  - Resource subscriptions aren't supported. `@server:uri` attaches a resource to a prompt.
  - `MCP_TOOL_TIMEOUT` defaults to about 28 hours. A stdio call ends after 30 minutes without a response or progress. Calls still running after 2 minutes are moved to the background.
  - Results over 50,000 characters are saved to a file, and `MAX_MCP_OUTPUT_TOKENS` is 25,000 by default.
  - `instructions` are cut at 4,096 characters.

## Open questions and defaults

| Question | Default, and why | What would change it |
|---|---|---|
| How push delivers | A notice with the Send's id, and `take_send` to take it (chosen): a dropped notice loses nothing | Claude Code acknowledging channel events |
| Which sessions push reaches | Every session of the repository, by common dir, as the hook matches; the first `take_send` wins (chosen) | Users with parallel sessions finding the race noisy: prefer the window's worktree |
| Resources | One read-only resource, `heres://selection`, for @-mentions (chosen) | Claude Code supporting subscriptions |
| Where the server lives | The CLI target, as `heres mcp`: it reuses the CLI's code and ships in the same binary | — |
| `--wait` and `heres hook` | Both stay: channels need a development flag at each launch | Channels leaving the research preview, with the plugin on an allowlist |
| Protocol revisions | 2025-11-25 and 2025-06-18; `-32601` for `server/discover` | Claude Code registering channels on 2026-07-28 |
| Clients without those revisions | Answered 2025-11-25, so that a 2025-03-26 client, which may batch, disconnects rather than misbehaving | A client that needs 2025-03-26 |
| The default repository | `CLAUDE_PROJECT_DIR`, else the working directory | Claude Code documenting the working directory, or `roots/list` being needed by another client |
| `open`'s shape | One tool taking a note's place fields, in place of `heres diff`'s revision syntax: one typed shape for notes, `open` and `link` | — |
| `link` | Up to 100 targets a call, as several `heres link` calls in one shell command | — |
| Pushed Sends | Only those whose time is after the server started, as a wait takes only new ones: a new session isn't handed an older Send unprompted, nor one left in a crashed app's file | — |
| Results | The CLI's JSON as text content. The selection keeps its 25,000-character budget, and reviews aren't budgeted, as in the CLI | A client that needs `structuredContent` |
| A wait's timeout | `isError`, with the CLI's message | — |
| `take_send` for a Send already taken | Not an error: it says another session, a wait or a prompt took it. A Send no longer in Heres is an error | — |
| Message size | Lines over 2 MiB get `-32700`, since note sets and replies are capped at 1 MiB | — |
| `serverInfo.version` | The enclosing app's `CFBundleShortVersionString`; `dev` outside a bundle, as under `swift run` | — |

## Risk and rollback

- **Read-only guarantee:** unchanged. The tools run the CLI's GitCore requests (resolving revisions and merge bases), and no git command is added.
- **Writes:** only the CLI's: note sets and replies handed to the app, and delivered markers.
- **stdout:** a stray `print` in the server's path would corrupt the protocol. The shared operations return their output, and only `run` prints. The stdio smoke test parses every line the server writes.
- **Lost Sends:**
  - A call cancelled or cut off just as it takes a Send could take it without delivering it. Cancellation is checked before each take, which leaves only that instant.
  - A client that abandons a wait without sending `notifications/cancelled` leaves it running. That wait then takes the next Send until its timeout. Step 2 checks whether Claude Code cancels a call the user interrupts.
- **Long-lived process:** the server runs for the whole session. Heres quitting and starting again is noticed through the running-app check and the state file, as by the CLI's waits. An upgrade replaces the binary under a running server, and the state file staying at version 1 keeps the two compatible.
- **Channels' research preview:** a change to the notice's contract breaks only push. The tools, the hook and the waits are unaffected.
- **Several sessions:** each session of the repository is notified of each Send. The ones that lose the race spend a turn on a `take_send` that says the Send was taken.
- **Stored state:** none. A client's server registration is the user's, removed with `claude mcp remove heres`.
- **Rollback:** revert the steps' commits, and remove the server from clients that registered it.

## Step index

Expected size: about 2,200 lines including tests.

| # | Step | Depends on | Verified by |
|---|---|---|---|
| 1 | The server and the place tools: `heres mcp` and its help; framing, lifecycle, revisions, `server/discover`, `ping`, `tools/list`, `tools/call`, cancellation, errors and EOF; the default repository; `PlaceInput` shared by notes, `open` and `link`; `open`, `link` and `show_notes`; README and `CLAUDE.md` | — | `swift test` (framing with U+2028, lifecycle, protocol errors, concurrent calls and cancellation on stub tools, argument errors, links and handed-over URLs on temporary repos); stdio smoke test with `swift run heres-cli mcp` on this repo, each line checked by node; launches, asked first: `open` and `show_notes` from Claude Code |
| 2 | Selection and reviews: `read_selection`, `wait_for_selection`, `read_reviews`, `wait_for_review` and `reply_to_review` on the CLI's shared operations; waits cancelled without taking; progress; the `heres://selection` resource; README | 1 | `swift test` (each tool on a temporary state folder, a cancelled wait taking nothing, progress at a short interval, resource reads and unknown URIs, the CLI's output unchanged); smoke test without Heres running; launches, asked first: a Send reaching `wait_for_selection` in the background, replies shown, an interrupted wait taking nothing, `@heres:heres://selection` |
| 3 | Push: the `claude/channel` capability, the watcher and its notices, `take_send`, the instructions' channel part; skill, README and `CLAUDE.md` | 2 | `swift test` (notices for new Sends of the repository's windows only, once each, none for Sends pending at start, `take_send`'s cases); launches, asked first: a session with the development flag notified and taking a Send; a session without it getting the Send through the hook; two sessions in two worktrees, one taking it; skill review |

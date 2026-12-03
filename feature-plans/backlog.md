# Plan backlog

Features agreed on but not planned yet, and the order to run them in alongside the plans already written. Each backlog entry gets its own `feature-plans/<feature-id>/` through the `plan-feature` skill. Plan each one after the plans it depends on have landed, and check its notes against the code at that point.

## Order

| # | Feature | State | Why here |
|---|---|---|---|
| 1 | `review-comments` | Backlog | Builds on `agent-notes`' cards, on the uncommitted changes and ranges, and sends reviews the way Send sends the selection. |
| 2 | `mcp-server` | Backlog | Mirrors the CLI once its agent commands are complete, and adds push. |
| 3 | `agent-plugin` | Backlog | Packages the skill, `heres hook` and 2's server. |
| — | `public-release` | Planned | Any time: publishes the repo and ships the Homebrew release. Before `agent-plugin`'s marketplace listing. Written before `partial-clone`, `agent-pointing`, `selection-handoff`, `working-tree`, `range-review` and `agent-notes` merged: check its steps against them first, such as whether its Homebrew caveats show the hook entry beside the skill link. |
| — | `agent-provenance` | Backlog | Independent: any time. |
| — | Other candidates | Unplanned | Listed at the end. |

Planned: `feature-plans/<feature-id>/` exists and its steps haven't run.

## Agent integration

An agent reaches Heres through the `heres` command, which the `heres` skill teaches: it cites commits, files and lines as `heres://` links built with `heres link`, opens a commit, the uncommitted changes or a range (`heres diff`) with a file and lines in the diff (in the background when asked), posts note sets the user steps through (`heres notes`), and reads the selection. Links come unprompted; opens and notes happen only when the user asks, and reads when the user refers to the selection. The user hands the selection over with Edit ▸ Send Selection to Agent (⌘↩): each Send reaches one agent, a waiting `heres selection --wait` or, through the `heres hook` prompt hook added by hand from the README, the next prompt of a session in that repository. The entries below let the user hand reviews to the agent and give both an MCP transport.

### review-comments

**Goal.** The user reviews an agent's work in Heres and sends the review back: comments on diff lines of the uncommitted changes or a range, sent as one batch; the agent answers each and marks it addressed while the diff refreshes.

**Depends on:** `agent-notes`, `range-review`, `working-tree` and `selection-handoff`, merged, for note cards, ranges, the uncommitted changes and Send.

**Known starting points:**
- Comments are notes the user writes, kept in the app. `agent-notes`' cards (`noteCard` in `web/js/notes-view.js`) already go under a note's last line, at the top of the diff, or in the details pane (`placeNotes` and `notesByPane` in `web/js/notes.js`), and are placed again on each refresh of the uncommitted changes or a working-tree range.
- A window holds one note set (`NoteSet` in `Sources/GitCore/Notes.swift`), which a new `heres notes` replaces. Notes have no ids.
- A Send names what it was on: `commit`, or `uncommitted`, with `parent`, and `range` while a range's combined changes show (`SelectionReport` in `Sources/GitCore/SelectionSnapshot.swift`). A `NoteAnchor` names the same with a file and lines, so a review can name what each comment is on the same way.
- Send Review delivers the batch as JSON (file, side, line range, the lines' text, comment) as Send delivers the selection, until `mcp-server` adds push. A Send is a window's `sent` in `selection.json` (`SentSelection` in `Sources/GitCore/SelectionSnapshot.swift`), taken once by `heres selection --wait` or `heres hook` through a `delivered/<id>` marker (`CLI.takeSend` in `Sources/heres-cli/SendWait.swift`). A window holds one Send, so a review needs its own key or kind beside it.
- The agent replies and resolves through `heres notes`, which today only posts a whole new set: answering or resolving one comment needs ids.

**Questions to settle:**
- How a review longer than the hook's 9,000-character context reaches the agent: `json(within:)` makes room by dropping selected lines only, so comments past the limit don't fit.
- Comments on lines the agent then changes: moved by matching their text, or marked outdated as GitHub does. Agent notes stay at their line numbers, listed at the top of the diff once it no longer shows them.
- How the user's comments and an agent's note set share a window, which holds one set.
- Whether a review belongs to the window, or to the uncommitted changes or range it was written on.
- Whether reviews survive a restart.
- Whether the review is part of `heres selection` or its own subcommand.

### mcp-server

**Goal.** Heres as a Model Context Protocol server: any MCP client, such as Claude Code, uses it through typed tools, and Heres can push to a running session.

**Depends on:** `review-comments`, so the CLI commands it mirrors are complete.

**Known starting points:**
- **Server.** `heres mcp`, JSON-RPC over stdio, written on Foundation (no SDK).
- **Tools** mirror the CLI: open a commit, the uncommitted changes or a range (lines, background), link, selection and its wait, notes, review. Inputs validate through GitCore as the CLI's do. No git query tools (see Decided against).
- **Notes** reach the app as `heres notes` hands them: a `NoteSet` file in Application Support's `notes/` folder, named by the `heres://open` URL's `notes` parameter.
- **Resources.** The selection as a resource the client subscribes to, updated by watching the state folder as `--wait` does (`CLI.waitForSend`).
- **Push.** Claude Code's channels let an MCP server send events into a running session, so Send and Send Review reach the session working in the repo without a waiting call or a prompt.

**Questions to settle:**
- The state of Claude Code channels (a research preview when this entry was written): how a session opts in, and whether a custom server can be one.
- Which session receives a Send when several work in the repo or its worktrees. Today the first to take it does.
- Whether `--wait` and `heres hook` stay once push works.
- Whether the server lives in the CLI target or a target of its own.

### agent-plugin

**Goal.** The agent integration ships as one Claude Code plugin: the skill, the prompt hook, the MCP server, and slash commands such as `/heres-review`.

**Depends on:** `mcp-server`; `public-release`, for distribution.

**Known starting points:**
- `scripts/install.sh` links `skills/heres` into `~/.claude/skills` and `$CLAUDE_CONFIG_DIR/skills`; the plugin replaces that link for users.
- The prompt hook is added by hand: the README's Prompt hook section shows the `UserPromptSubmit` entry running `heres hook`. The plugin's hook replaces it. Each Send is taken once, so a hand-added entry beside the plugin's delivers nothing twice.
- The plugin calls the CLI the app bundle ships (`Contents/Helpers/heres`), from PATH.
- Homebrew installs the app and the CLI; the plugin is added in Claude Code from a marketplace.

**Questions to settle:**
- The marketplace: the public repo itself, or a repo of its own like the tap.
- How the plugin handles an installed CLI too old for its calls.
- Whether `install.sh` keeps linking the skill for development.

### agent-provenance

**Goal.** Show which history agents wrote.

**Depends on:** nothing.

**Known starting points:**
- **Badges.** Commits with a `Co-Authored-By:` trailer naming an agent get a badge and a filter (`web/js/filter.js`). The log format (`Sources/GitCore/GitCommand.swift`) carries the subject only; it gains a trailer field such as `%(trailers:key=Co-authored-by,valueonly)`.
- **Worktrees.** `worktree list --porcelain`, a new read-only subcommand, labels branches checked out in other worktrees, where parallel agents work.
- **Sessions (research).** Linking a commit to the Claude Code session that produced it, from the transcripts under `~/.claude/projects/`. Their format is internal and changes, and reading them raises privacy questions for a public app. Investigate before planning.

**Questions to settle:**
- Which trailers count as an agent, and whether that's configurable.
- Where worktrees show: in the graph's ref labels or in a list.

## Decided against

- **An agent panel in the app** (running `claude -p`): it duplicates the session the user already has, adds a runtime dependency, and needs a locked-down tool set to stay read-only. Send and `mcp-server` send to the existing session instead.
- **Git queries for agents** through the CLI or the MCP server (log, show, a graph export): agents run git themselves.

## Other candidates

`log-viewer/summary.md`'s out-of-scope list names further v2 candidates: file history, blame, image previews, syntax colouring and expanding diff context. `working-tree/summary.md`'s adds `-C <path>` for `heres diff`, line counts for untracked files, changes inside submodules, and Download for the uncommitted changes in a partial clone. `range-review/summary.md`'s adds picking a range in the app, marking a range within the full graph, commit ranges that follow a branch, path-limited ranges, links to working-tree ranges, Download for a working-tree range, and a shortcut for the range's toggle and close button. `agent-notes/summary.md`'s adds notes that outlast the window, several sets per window, dismissing single notes, marks for notes in the files pane and the log, links in notes, and links to note sets.

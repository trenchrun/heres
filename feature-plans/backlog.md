# Plan backlog

Features agreed on but not planned yet, and the order to run them in alongside the plans already written. Each backlog entry gets its own `feature-plans/<feature-id>/` through the `plan-feature` skill. Plan each one after the plans it depends on have landed, and check its notes against the code at that point.

## Order

| # | Feature | State | Why here |
|---|---|---|---|
| 1 | `agent-plugin` | Backlog | Packages the skills, `heres hook` with `agent-status`' events, and `heres mcp` with `worktree-overview`'s tool group. |
| — | `public-release` | Planned | Publishes the repo and ships the Homebrew release. Before `agent-plugin`'s marketplace listing. Its Homebrew caveats link `agent-context`'s skills from Heres' Application Support folder. Written before `partial-clone`, `agent-pointing`, `selection-handoff`, `working-tree`, `range-review`, `agent-notes`, `review-comments`, `agent-provenance`, `mcp-server`, `repo-windows`, `agent-status` and `worktree-overview` merged: check its steps against them first, such as whether its caveats show the hook entries and `heres mcp` beside the skill links. The runtime git floor is 2.36 since `agent-provenance`. |
| — | `agent-sessions` | Backlog (research) | Would link `agent-provenance`'s agent commits to sessions. Investigate before planning. |
| — | Other candidates | Unplanned | Listed at the end. |

Planned: `feature-plans/<feature-id>/` exists and its steps haven't run.

## Agent integration

An agent reaches Heres through the `heres` command or the `heres mcp` server. The on-request `heres` skill teaches the command: it opens a commit, the uncommitted changes or a range (`heres diff`) with a file and lines in the diff (in the background when asked), posts note sets the user steps through (`heres notes`), reads the selection, and prints the worktree overview (`heres worktrees`). The small `heres-links` skill has agents cite commits, files and lines as `heres://` links built with `heres link`, unprompted. Heres writes both skills to its Application Support folder at launch. Opens and notes happen only when the user asks, and reads when the user refers to the selection or asks about the worktrees; reads print the least by default, with `--all` for the rest. The user hands the selection over with Edit ▸ Send Selection to Agent (⌘↩): each Send reaches one agent, a waiting `heres selection --wait` or, through the `heres hook` Claude Code hooks added by hand from the README, the next prompt of the session working in the worktree it was sent from, or of any session in the repository when none works there. The user reviews the agent's work with comments on diff lines and hands them over with Edit ▸ Send Review to Agent (⇧⌘↩), which reaches `heres review --wait`, `heres review` or the hook the same way; the agent answers each comment with `heres review reply`. The same hooks record each session's status (idle, working, needs you, done) and task, which the toolbar, the worktree switcher, the worktree overview and, when turned on, the Dock badge show. `heres mcp` serves the same commands as MCP tools to any client, the overview as `read_worktrees`. It also notifies Claude Code sessions that load it as a channel of each Send from the worktree they work in, or from a worktree no session works in, and `take_send` takes it. Heres' Settings turn each of these off and state what it costs an agent's context, the server's tool groups and push included. Commits agents wrote get an icon and the Agents toggle, branches and detached HEADs checked out in other worktrees get labels, and dirty worktrees' HEADs get a changes mark. The entries below package the integration and link commits to the sessions that wrote them.

### agent-plugin

**Goal.** The agent integration ships as one Claude Code plugin: the skills, the hooks, the MCP server, and slash commands such as `/heres-review`.

**Depends on:** `public-release`, for distribution. `agent-context`, `mcp-server`, `agent-status` and `worktree-overview`, merged, for the skills, settings, server, hook events and the worktree tool group.

**Known starting points:**
- Heres writes the `heres` and `heres-links` skills into its Application Support folder at each launch (`Sources/Heres/AgentSkills.swift`). `scripts/install.sh` links them into `~/.claude/skills` and `$CLAUDE_CONFIG_DIR/skills`, and the plugin replaces those links for users.
- The hooks are added by hand: the README's Claude Code hooks section lists nine entries running `heres hook`: `SessionStart`, `UserPromptSubmit`, `PreToolUse` (matcher `AskUserQuestion`), `PermissionRequest`, `PostToolUse`, `PostToolUseFailure`, `Notification` (matcher `idle_prompt`), `Stop` and `SessionEnd`. The plugin's hooks replace them. Each Send is taken once and each event sets the same state, so a hand-added entry beside the plugin's delivers nothing twice.
- A hook entry runs `heres hook` itself or from a shell: the hook finds the session's Claude Code process by walking up past shells (`Sources/ProcessLookup/ProcessLookup.swift`), and a wrapper program that isn't a shell makes the session look gone.
- Turning Links unprompted off adds `disable-model-invocation: true` to the installed `heres-links`, which takes its description out of every session.
  - A plugin's skills sit in Claude Code's plugin cache, which Heres doesn't write.
  - `skillOverrides` doesn't apply to plugin skills (Claude Code 2.1.335's docs).
  - A plugin's skills can be turned off only with the whole plugin.
- Heres' Settings decide whether the hook delivers and records statuses, whether a session's first prompt is kept as its task, and which tool groups and notices the server serves. So the plugin can ship all three, leaving the choice to Heres' Settings.
- The plugin calls the CLI the app bundle ships (`Contents/Helpers/heres`), from PATH. A `heres hook` from before `agent-status` rejects every event but `UserPromptSubmit`, exiting 1, which Claude Code shows as a non-blocking error on each event.
- Homebrew installs the app and the CLI; the plugin is added in Claude Code from a marketplace.
- The server goes in the plugin's `.mcp.json` (or `mcpServers` in `plugin.json`) running `heres mcp`. Its tools are then named `mcp__plugin_<plugin>_<server>__<tool>`, and the channel `source` is `plugin:<plugin>:<server>`.
- The README tells users to add the server by hand (`claude mcp add --scope user heres -- heres mcp`). A hand-added server beside the plugin's runs twice: two sets of tools and two notices for each Send.
- `--dangerously-load-development-channels server:heres` found the server in a project `.mcp.json` in `mcp-server`'s launch run, but not one given with `--mcp-config`. Whether it finds one added with `claude mcp add` wasn't tested.
- A plugin binds its server as a channel with a `channels` entry in `plugin.json` (`{"server": "<key in mcpServers>"}`). A session turns it on with `--channels plugin:<name>@<marketplace>`. That flag accepts only allowlisted plugins: `claude-plugins-official` by default, or an organization's `allowedChannelPlugins`. Any other plugin needs `--dangerously-load-development-channels plugin:<name>@<marketplace>`, interactively, at each launch. Checked against Claude Code 2.1.335's docs, while channels are a research preview.
- Push follows a session into the worktree it works in by the server's own Claude Code process, which it finds as the hook does (`Sources/heres-cli/MCPChannel.swift`). Check that a plugin's server runs as a child of `claude`, as a hand-added one does.

**Questions to settle:**
- The marketplace: the public repo itself, or a repo of its own like the tap.
- How the plugin handles an installed CLI too old for its calls.
- How the links setting reaches a plugin's `heres-links`: the plugin ships only `heres` and leaves `heres-links` to the Application Support link, or it ships both, and the setting no longer hides `heres-links`.
- Whether `install.sh` keeps linking the skills for development.
- Whether to seek a listing in `claude-plugins-official`, so that `--channels` accepts the plugin without the development flag.
- What the README's hand-added server and hooks become once the plugin exists: kept for other clients, or replaced for Claude Code.

### agent-sessions

**Goal.** Link an agent commit to the session that wrote it.

**Depends on:** `agent-provenance`, merged, for the agent commits and their trailers in the log (`web/js/agents.js`). `agent-status`, merged, for the session records.

**Known starting points:**
- **Transcripts.** Claude Code keeps them under `~/.claude/projects/`. Their format is internal and changes, and reading them raises privacy questions for a public app.
- **Trailers.** Some agents already write a link into the commit, checked in December 2026:
  - Claude Code adds `Claude-Session: https://claude.ai/code/session_<id>`, but only in cloud and Remote Control sessions (`attribution.sessionUrl`). Local terminal sessions add nothing.
  - Copilot's coding agent adds `Agent-Logs-Url`, linking to its session logs. The value's format isn't documented.
- **Session records.** The hook keeps one per session, `sessions/<session_id>.json` in Heres' Application Support folder (`AgentSession` in `Sources/GitCore/AgentSession.swift`): its folder, worktree, state, times, Claude Code process and task. A record is deleted when its session ends or its process exits, so it can't link a commit once the session is over. The hook sees each tool call (`PostToolUse`).
- **Worktrees.** A `.claude/worktrees/<name>` worktree maps to a session indirectly: `claude --worktree <name> --resume <session-id>` resumes it.
- No documented git notes or other commit-to-session mapping exists for Claude Code.

**Questions to settle:**
- Whether trailer links alone are enough, without reading transcripts.
- Whether the hook keeps the commits each session made after the session ends.
- Whether reading local transcripts is acceptable for a public app, and how the user opts in.
- Where a session shows: the details pane, or the agent icon's tooltip.

## Decided against

- **An agent panel in the app** (running `claude -p`): it duplicates the session the user already has, adds a runtime dependency, and needs a locked-down tool set to stay read-only. Send and `heres mcp` send to the existing session instead.
- **Git queries for agents** through the CLI or the MCP server (log, show, a graph export): agents run git themselves.

## Other candidates

`log-viewer/summary.md`'s out-of-scope list names further v2 candidates: file history, blame, image previews, syntax colouring and expanding diff context. `working-tree/summary.md`'s adds `-C <path>` for `heres diff`, line counts for untracked files, changes inside submodules, and Download for the uncommitted changes in a partial clone. `range-review/summary.md`'s adds picking a range in the app, marking a range within the full graph, commit ranges that follow a branch, path-limited ranges, links to working-tree ranges, Download for a working-tree range, and a shortcut for the range's toggle and close button. `agent-notes/summary.md`'s adds notes that outlast the window, several sets per window, dismissing single notes, marks for notes in the files pane and the log, links in notes, and links to note sets. `review-comments/summary.md`'s adds reviews that outlast the window or Heres, several reviews per window, threads and reopening addressed comments, editing sent comments, comments that span hunks or have no file, showing whether a review was taken, marks for comments in the files pane and the log, a list of a review's comments, and links to comments. `mcp-server/summary.md`'s adds MCP revision 2026-07-28 once Claude Code registers channels on it, HTTP transports, resource subscriptions, `structuredContent`, and applying a change to its switches in a running session. `agent-context/summary.md`'s adds `heres settings`, measuring the installed skills at runtime, a setting for the `heres` skill, a hook limit apart from the size limit, and scoping `heres selection --wait` to a repository. `agent-provenance/summary.md`'s adds per-agent logos once a vendor grants written permission, a settings UI for agent patterns and turning off a built-in agent, matching the committer, refreshing when a worktree's folder is deleted outside git, a menu command for the Agents toggle, and agent marks in the CLI, the selection report and the MCP server. `repo-windows/summary.md`'s adds a menu command or shortcut to switch worktrees, marking worktrees whose hidden page a background open updated, closing idle hidden pages to save memory, switching away from or refreshing a shown worktree that was removed, and showing a diff layout change in the other pages before they reload. `agent-status/summary.md`'s adds statuses in the CLI's output or an MCP tool, status marks on the graph's worktree labels, clicking a status to switch worktrees, macOS notifications, agents other than Claude Code, MCP elicitation dialogs and `permission_prompt` notifications as sources of needs you, a state for a session paused on background tasks after `Stop`, routing for the waits and `heres review`, and statuses of repositories without a window. `worktree-overview/summary.md`'s adds watching other worktrees' folders or refreshing their numbers on a timer, overlap by hunks, choosing the base in the app or per worktree for stacked branches, a menu command or shortcut for the overview, an MCP resource for the overview, and further context-menu items: comparing a commit with the working tree, HEAD or the selected commit, showing only a branch or reviewing its work, Copy Path and Reveal in Finder on file rows, and Open in Terminal.

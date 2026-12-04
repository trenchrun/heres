# Plan backlog

Features agreed on but not planned yet, and the order to run them in alongside the plans already written. Each backlog entry gets its own `feature-plans/<feature-id>/` through the `plan-feature` skill. Plan each one after the plans it depends on have landed, and check its notes against the code at that point.

## Order

| # | Feature | State | Why here |
|---|---|---|---|
| 1 | `repo-windows` | Backlog | One window per repository with a current worktree; 2 and 3 build on it. |
| 2 | `worktree-overview` | Backlog | After 1. Independent of 3. |
| 3 | `agent-status` | Backlog | After 1. Routing a Send to its worktree's session covers `heres mcp`'s push too. |
| 4 | `agent-plugin` | Backlog | Packages the skills, `heres hook` with 3's events, and `heres mcp`. |
| — | `public-release` | Planned | Publishes the repo and ships the Homebrew release. Before `agent-plugin`'s marketplace listing. Its Homebrew caveats link `agent-context`'s skills from Heres' Application Support folder. Written before `partial-clone`, `agent-pointing`, `selection-handoff`, `working-tree`, `range-review`, `agent-notes`, `review-comments`, `agent-provenance` and `mcp-server` merged: check its steps against them first, such as whether its caveats show the hook entry and `heres mcp` beside the skill links. The runtime git floor is 2.36 since `agent-provenance`. |
| — | `agent-sessions` | Backlog (research) | Would link `agent-provenance`'s agent commits to sessions. Investigate before planning. |
| — | Other candidates | Unplanned | Listed at the end. |

Planned: `feature-plans/<feature-id>/` exists and its steps haven't run.

## Agent integration

An agent reaches Heres through the `heres` command or the `heres mcp` server. The on-request `heres` skill teaches the command: it opens a commit, the uncommitted changes or a range (`heres diff`) with a file and lines in the diff (in the background when asked), posts note sets the user steps through (`heres notes`), and reads the selection. The small `heres-links` skill has agents cite commits, files and lines as `heres://` links built with `heres link`, unprompted. Heres writes both skills to its Application Support folder at launch. Opens and notes happen only when the user asks, and reads when the user refers to the selection; reads print the least by default, with `--all` for the rest. The user hands the selection over with Edit ▸ Send Selection to Agent (⌘↩): each Send reaches one agent, a waiting `heres selection --wait` or, through the `heres hook` prompt hook added by hand from the README, the next prompt of a session in that repository. The user reviews the agent's work with comments on diff lines and hands them over with Edit ▸ Send Review to Agent (⇧⌘↩), which reaches `heres review --wait`, `heres review` or the hook the same way; the agent answers each comment with `heres review reply`. `heres mcp` serves the same commands as MCP tools to any client. It also notifies Claude Code sessions that load it as a channel of each Send from a window of their worktree, and `take_send` takes it. Heres' Settings turn each of these off and state what it costs an agent's context, the server's tool groups and push included. Commits agents wrote get an icon and the Agents toggle, and branches and detached HEADs checked out in other worktrees get labels. The entries below package the integration and link commits to the sessions that wrote them.

### agent-plugin

**Goal.** The agent integration ships as one Claude Code plugin: the skills, the prompt hook, the MCP server, and slash commands such as `/heres-review`.

**Depends on:** `agent-status`, for the hook events it adds; `public-release`, for distribution. `agent-context` and `mcp-server`, merged, for the skills, settings and server.

**Known starting points:**
- Heres writes the `heres` and `heres-links` skills into its Application Support folder at each launch (`Sources/Heres/AgentSkills.swift`). `scripts/install.sh` links them into `~/.claude/skills` and `$CLAUDE_CONFIG_DIR/skills`, and the plugin replaces those links for users.
- The prompt hook is added by hand: the README's Prompt hook section shows the `UserPromptSubmit` entry running `heres hook`. The plugin's hook replaces it. Each Send is taken once, so a hand-added entry beside the plugin's delivers nothing twice.
- `agent-status` adds hook entries for more events, and `heres hook --describe` as an opt-in. The plugin ships the entries; whether it turns the opt-in on is the user's choice.
- Turning Links unprompted off adds `disable-model-invocation: true` to the installed `heres-links`, which takes its description out of every session.
  - A plugin's skills sit in Claude Code's plugin cache, which Heres doesn't write.
  - `skillOverrides` doesn't apply to plugin skills (Claude Code 2.1.335's docs).
  - A plugin's skills can be turned off only with the whole plugin.
- Heres' Settings decide whether the hook delivers, and which tool groups and notices the server serves. So the plugin can ship all three, leaving the choice to Heres' Settings.
- The plugin calls the CLI the app bundle ships (`Contents/Helpers/heres`), from PATH.
- Homebrew installs the app and the CLI; the plugin is added in Claude Code from a marketplace.
- The server goes in the plugin's `.mcp.json` (or `mcpServers` in `plugin.json`) running `heres mcp`. Its tools are then named `mcp__plugin_<plugin>_<server>__<tool>`, and the channel `source` is `plugin:<plugin>:<server>`.
- The README tells users to add the server by hand (`claude mcp add --scope user heres -- heres mcp`). A hand-added server beside the plugin's runs twice: two sets of tools and two notices for each Send.
- `--dangerously-load-development-channels server:heres` found the server in a project `.mcp.json` in `mcp-server`'s launch run, but not one given with `--mcp-config`. Whether it finds one added with `claude mcp add` wasn't tested.
- A plugin binds its server as a channel with a `channels` entry in `plugin.json` (`{"server": "<key in mcpServers>"}`). A session turns it on with `--channels plugin:<name>@<marketplace>`. That flag accepts only allowlisted plugins: `claude-plugins-official` by default, or an organization's `allowedChannelPlugins`. Any other plugin needs `--dangerously-load-development-channels plugin:<name>@<marketplace>`, interactively, at each launch. Checked against Claude Code 2.1.335's docs, while channels are a research preview.

**Questions to settle:**
- The marketplace: the public repo itself, or a repo of its own like the tap.
- How the plugin handles an installed CLI too old for its calls.
- How the links setting reaches a plugin's `heres-links`: the plugin ships only `heres` and leaves `heres-links` to the Application Support link, or it ships both, and the setting no longer hides `heres-links`.
- Whether `install.sh` keeps linking the skills for development.
- Whether to seek a listing in `claude-plugins-official`, so that `--channels` accepts the plugin without the development flag.
- What the README's hand-added server and hook become once the plugin exists: kept for other clients, or replaced for Claude Code.

### agent-sessions

**Goal.** Link an agent commit to the session that wrote it.

**Depends on:** `agent-provenance`, merged, for the agent commits and their trailers in the log (`web/js/agents.js`).

**Known starting points:**
- **Transcripts.** Claude Code keeps them under `~/.claude/projects/`. Their format is internal and changes, and reading them raises privacy questions for a public app.
- **Trailers.** Some agents already write a link into the commit, checked in December 2026:
  - Claude Code adds `Claude-Session: https://claude.ai/code/session_<id>`, but only in cloud and Remote Control sessions (`attribution.sessionUrl`). Local terminal sessions add nothing.
  - Copilot's coding agent adds `Agent-Logs-Url`, linking to its session logs. The value's format isn't documented.
- **Worktrees.** A `.claude/worktrees/<name>` worktree maps to a session indirectly: `claude --worktree <name> --resume <session-id>` resumes it. `agent-status` records each session's id with the worktree it works in, from the hook.
- No documented git notes or other commit-to-session mapping exists for Claude Code.

**Questions to settle:**
- Whether trailer links alone are enough, without reading transcripts.
- Whether reading local transcripts is acceptable for a public app, and how the user opts in.
- Where a session shows: the details pane, or the agent icon's tooltip.

## Worktrees

Parallel agents each work in a worktree on a branch of their own, and the user needs to see what each worktree does and move between them. Each worktree opens its own window today, keyed by its top level and titled with its folder, unaware of the repository's other worktrees. `agent-provenance`, merged, reads `git worktree list --porcelain -z` with the refs, labels the branches and detached HEADs checked out in other worktrees, and lists the detached HEADs' commits in the All branches log. The entries below make the repository the window's unit, give an overview of its worktrees, and show what the agent in each is doing.

**Decided:**
- One window per repository, with a current worktree to switch between; not a window per worktree grouped as tabs.
- The base branch a worktree's work is measured against is detected, not set by the user.
- Agent status comes from Claude Code's hooks. Keeping a session's prompt as its worktree's description is opt-in.
- Read-only: Heres doesn't create, remove, lock, unlock or prune worktrees. It shows a command to copy instead.

**Shared findings:**
- Claude Code's worktrees (`EnterWorktree`, `claude --worktree <name>`) live in `.claude/worktrees/<name>` inside the main checkout, on the branch `worktree-<name>`. `scripts/run_plan.sh` makes the same.
- In the code, "worktree" means the working tree: the bridge event `worktree` (`Sources/Heres/Bridge.swift`), `onWorktreeChange` (`Sources/Heres/RepoWatcher.swift`) and `RefreshFilter.isWorktreeChange`. Names for linked worktrees need to avoid the clash.

### repo-windows

**Goal.** One window per repository. The window shows one of its worktrees at a time, switched from the toolbar, and each worktree keeps its own view.

**Depends on:** `agent-provenance`, merged, for the worktree read and labels.

**Known starting points:**
- Windows are keyed by their top level (`RepoKey` in `Sources/GitCore/RepoKey.swift`, `windows` in `Sources/Heres/AppDelegate.swift`). `RepoInfo` already carries `commonDir` (`Sources/GitCore/GitClient.swift`), which the hook and `heres review` match windows by.
- A `GitClient` serves one top level. The uncommitted changes, ahead/behind, Pull's checked-out branch and Follow HEAD belong to the current worktree.
- `agent-provenance`'s `worktreeMarks(worktrees, root)` leaves out the window's own worktree by its top level. With a current worktree, that's the current one, so the labels follow a switch.
- A window watches one root and its git dirs (`RepoWatcher`). `RefreshFilter.isWorktreeChange` accepts any path under the root outside the git dirs, so edits in a nested `.claude/worktrees/<name>` refresh the main worktree's uncommitted changes.
- `heres://open`'s `repo` (`Sources/GitCore/OpenTarget.swift`) names a folder; one in another worktree of an open repository switches that window. The CLI's commands act on the current directory's repo. Recents record the top level (`noteNewRecentDocumentURL` in `AppDelegate.swift`).
- The window's title and subtitle show the folder's name and path (`RepoWindowController.swift`). The toolbar's branch selector is `#scope` in `web/index.html`.
- The selection state file has one entry per window, its top level as `repo` (`WindowSelection` in `Sources/GitCore/SelectionSnapshot.swift`). A window's Send, review and note set are on what it shows, so on one worktree at a time.
- `heres mcp` pushes a Send only to the sessions whose top level is the sending window's `repo` (`Sources/heres-cli/MCPChannel.swift`). With a current worktree, that `repo` is the current one.

**Questions to settle:**
- What a switch does to a review with unsent drafts, a note set and an open range: kept per worktree and restored, or left behind.
- Whether `--background` and a clicked link switch the window's worktree.
- Where the switcher sits: beside the branch selector, or in it.
- How a Send records its worktree, and whether `heres selection` lists one entry per window or per worktree.
- Whether opening a nested worktree's folder from File ▸ Open or Recents switches to it.

### worktree-overview

**Goal.** See what each worktree does at a glance: its branch, its work since the base branch, its uncommitted changes, how recently it changed, which files it shares with other worktrees, and whether it can be cleaned up.

**Depends on:** `repo-windows`.

**Known starting points:**
- **Rows:** the branch or detached HEAD; the folder, a `.claude/worktrees/<name>` one shown as `<name>`; commits ahead of and behind the base; changed files; last activity; the branch description (`branch.<name>.description`, read with `config`); locked and prunable, from `worktree list`.
- **Base:** `origin/HEAD`, then `main`, then `master`. The refs reply already carries `origin/HEAD`'s target (`%(symref)`).
- **The worktree's work:** a row opens the range `heres diff --merge-base <base>` opens in that worktree: its working tree against the merge base, uncommitted changes included.
- **A changes mark** on each dirty worktree's HEAD in the graph, with its count of changed files. Each worktree needs a `status` run in its folder; `agent-provenance` left other worktrees' uncommitted changes out.
- **Overlap:** worktrees whose changed paths against the base, commits and uncommitted changes together, share a path get a warning naming the paths.
- **Cleanup hints:** merged into the base and clean, folder missing, locked, each with the git command to copy.
  - This repo squash-merges: `worktree-agent-notes` and `worktree-review-comments`, merged as #10 and #11, aren't ancestors of `main` (`merge-base --is-ancestor`). Only `worktree-agent-notes` has a gone upstream (`%(upstream:track)`); the other's remote branch still exists.
  - `merge-tree --write-tree` writes tree objects, which requests can't.
- **Last activity:** the later of the HEAD commit's date and the uncommitted files' modification times. GitCore reads a working file's size and small content, not its time.
- **`heres worktrees`** prints the overview as JSON for agents: compact by default, with a flag for more, as `agent-context` decided.

**Questions to settle:**
- How to tell a squash-merged branch is merged without writing: a gone upstream, the branch's changed files matching the base, or both.
- Live numbers: watching every worktree's folder, or computing the rows when the overview opens and on focus. Either runs a `status` per worktree.
- Where the overview lives: a toolbar popover or a sidebar.
- Overlap by paths only, or by overlapping hunks.
- The base of a branch cut from another feature branch.
- Whether `heres mcp` gains a tool for the overview, in a tool group of its own.

### agent-status

**Goal.** Each worktree shows what its agent is doing (working, needs the user, done, idle) and, when the user opts in, the task it was given. Sends and reviews reach the session working in their worktree.

**Depends on:** `repo-windows`. `mcp-server`, merged, whose push the routing covers.

**Known starting points:**
- `heres hook` takes only `UserPromptSubmit` and rejects other events (`hook_event_name` in `Sources/heres-cli/Hook.swift`). It reads `cwd` and matches windows by common dir. Claude Code's hook input also carries `session_id`, which the hook doesn't read yet.
- **States:** `SessionStart` and `UserPromptSubmit` mean working; `Notification` (a permission prompt, or idle input) means it needs the user; `Stop` means done, waiting for review; `SessionEnd` means gone. Check the events and their inputs against Claude Code's hook docs when planning. Statuses are kept by session id and folder in Heres' Application Support folder.
- For the new events the hook prints nothing and exits 0: a `SessionStart` hook's output enters the session's context as `UserPromptSubmit`'s does, and a `Stop` hook that exits with code 2 or prints `"decision": "block"` keeps the session going.
- Its switches are settings, as `agent-context`'s are: an `AgentSettings` key, a row in `web/js/settings-model.js` with its cost from `AgentCosts`, and a check in the hook.
- **Description:** `heres hook --describe` keeps the session's first prompt as its worktree's description. Without the flag, no prompt text is kept.
- **Scripts:** a command such as `heres status "<text>"` sets the description, for `scripts/run_plan.sh` to report its step. It runs each step as a headless session in the plan's worktree: check that hooks fire in headless sessions.
- **Routing:** `heres mcp` pushes a Send to the sessions in the window's worktree; the hook and the waits take it in any worktree, the first to ask getting it. With sessions mapped to worktrees, the hook can prefer the session in the Send's worktree too, and push can fall back to the repository when no session works in that worktree.
- The README's Prompt hook section adds one `UserPromptSubmit` entry; each new event needs its own. `agent-plugin` later ships them.

**Questions to settle:**
- Whether "needs the user" also posts a macOS notification or badges the Dock icon.
- When a status expires without events, such as a session killed before `SessionEnd`.
- Agents other than Claude Code with hooks of their own.
- Whether a Send with no session in its worktree falls back to any session in the repository.
- Where statuses show besides the overview: the worktree labels in the graph, the window title.

## Decided against

- **An agent panel in the app** (running `claude -p`): it duplicates the session the user already has, adds a runtime dependency, and needs a locked-down tool set to stay read-only. Send and `heres mcp` send to the existing session instead.
- **Git queries for agents** through the CLI or the MCP server (log, show, a graph export): agents run git themselves.

## Other candidates

`log-viewer/summary.md`'s out-of-scope list names further v2 candidates: file history, blame, image previews, syntax colouring and expanding diff context. `working-tree/summary.md`'s adds `-C <path>` for `heres diff`, line counts for untracked files, changes inside submodules, and Download for the uncommitted changes in a partial clone. `range-review/summary.md`'s adds picking a range in the app, marking a range within the full graph, commit ranges that follow a branch, path-limited ranges, links to working-tree ranges, Download for a working-tree range, and a shortcut for the range's toggle and close button. `agent-notes/summary.md`'s adds notes that outlast the window, several sets per window, dismissing single notes, marks for notes in the files pane and the log, links in notes, and links to note sets. `review-comments/summary.md`'s adds reviews that outlast the window or Heres, several reviews per window, threads and reopening addressed comments, editing sent comments, comments that span hunks or have no file, showing whether a review was taken, marks for comments in the files pane and the log, a list of a review's comments, and links to comments. `mcp-server/summary.md`'s adds MCP revision 2026-07-28 once Claude Code registers channels on it, HTTP transports, resource subscriptions, `structuredContent`, and applying a change to its switches in a running session. `agent-context/summary.md`'s adds `heres settings`, measuring the installed skills at runtime, a setting for the `heres` skill, a hook limit apart from the size limit, and scoping `heres selection --wait` to a repository. `agent-provenance/summary.md`'s adds per-agent logos once a vendor grants written permission, a settings UI for agent patterns and turning off a built-in agent, matching the committer, refreshing when a worktree's folder is deleted outside git, a menu command for the Agents toggle, and agent marks in the CLI, the selection report and the MCP server; its worktree list pane, opening a worktree from its label, worktrees in the branch selector and other worktrees' uncommitted changes are in the Worktrees entries.

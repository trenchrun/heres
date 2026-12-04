# Plan backlog

Features agreed on but not planned yet, and the order to run them in alongside the plans already written. Each backlog entry gets its own `feature-plans/<feature-id>/` through the `plan-feature` skill. Plan each one after the plans it depends on have landed, and check its notes against the code at that point.

## Order

| # | Feature | State | Why here |
|---|---|---|---|
| 1 | `worktree-overview` | Backlog | Builds on `repo-windows`' worktree list and pages. Independent of 2. |
| 2 | `agent-status` | Backlog | Builds on `repo-windows`' pages. Routing a Send to its worktree's session covers `heres mcp`'s push too. |
| 3 | `agent-plugin` | Backlog | Packages the skills, `heres hook` with 2's events, and `heres mcp`. |
| — | `public-release` | Planned | Publishes the repo and ships the Homebrew release. Before `agent-plugin`'s marketplace listing. Its Homebrew caveats link `agent-context`'s skills from Heres' Application Support folder. Written before `partial-clone`, `agent-pointing`, `selection-handoff`, `working-tree`, `range-review`, `agent-notes`, `review-comments`, `agent-provenance`, `mcp-server` and `repo-windows` merged: check its steps against them first, such as whether its caveats show the hook entry and `heres mcp` beside the skill links. The runtime git floor is 2.36 since `agent-provenance`. |
| — | `agent-sessions` | Backlog (research) | Would link `agent-provenance`'s agent commits to sessions. Investigate before planning. |
| — | Other candidates | Unplanned | Listed at the end. |

Planned: `feature-plans/<feature-id>/` exists and its steps haven't run.

## Agent integration

An agent reaches Heres through the `heres` command or the `heres mcp` server. The on-request `heres` skill teaches the command: it opens a commit, the uncommitted changes or a range (`heres diff`) with a file and lines in the diff (in the background when asked), posts note sets the user steps through (`heres notes`), and reads the selection. The small `heres-links` skill has agents cite commits, files and lines as `heres://` links built with `heres link`, unprompted. Heres writes both skills to its Application Support folder at launch. Opens and notes happen only when the user asks, and reads when the user refers to the selection; reads print the least by default, with `--all` for the rest. The user hands the selection over with Edit ▸ Send Selection to Agent (⌘↩): each Send reaches one agent, a waiting `heres selection --wait` or, through the `heres hook` prompt hook added by hand from the README, the next prompt of a session in that repository. The user reviews the agent's work with comments on diff lines and hands them over with Edit ▸ Send Review to Agent (⇧⌘↩), which reaches `heres review --wait`, `heres review` or the hook the same way; the agent answers each comment with `heres review reply`. `heres mcp` serves the same commands as MCP tools to any client. It also notifies Claude Code sessions that load it as a channel of each Send from their worktree, and `take_send` takes it. Heres' Settings turn each of these off and state what it costs an agent's context, the server's tool groups and push included. Commits agents wrote get an icon and the Agents toggle, and branches and detached HEADs checked out in other worktrees get labels. The entries below package the integration and link commits to the sessions that wrote them.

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

Parallel agents each work in a worktree on a branch of their own, and the user needs to see what each worktree does and move between them. `agent-provenance`, merged, reads `git worktree list --porcelain -z` with the refs, labels the branches and detached HEADs checked out in other worktrees, and lists the detached HEADs' commits in the All branches log. `repo-windows`, merged, gives each repository one window, titled with the repository's name, which shows one of its worktrees at a time and switches between them from the toolbar. The entries below give an overview of a repository's worktrees and show what the agent in each is doing.

**Decided:**
- The base branch a worktree's work is measured against is detected, not set by the user.
- Agent status comes from Claude Code's hooks. Keeping a session's prompt as its worktree's description is opt-in.
- Read-only: Heres doesn't create, remove, lock, unlock or prune worktrees. It shows a command to copy instead.

**Shared findings:**
- Claude Code's worktrees (`EnterWorktree`, `claude --worktree <name>`) live in `.claude/worktrees/<name>` inside the main checkout, on the branch `worktree-<name>`. `scripts/run_plan.sh` makes the same.
- In the code, "worktree" means a git worktree. The working tree is `workingTree`: the bridge event, `RepoWatcher`'s `onWorkingTreeChange` and `RefreshFilter.isWorkingTreeChange`.
- **Windows and pages.** A window is keyed by its repository's common dir (`windows` in `Sources/Heres/AppDelegate.swift`). It holds a `WorktreePage` for each worktree it has shown (`Sources/Heres/WorktreePage.swift`): a `GitClient`, bridge, web view and watcher. Only the shown page's watcher runs. A page shown again reloads on the `shown` event.
- **The worktree list.** GitCore's `Worktree` (`Sources/GitCore/Worktree.swift`) keeps each worktree's top level and whether it's bare or prunable, read by `GitClient.worktrees()`. The window reads the list when it opens, when it becomes key, after a switch and on each ref change (`readWorktrees` in `Sources/Heres/RepoWindowController.swift`). The page's `parseWorktrees` (`web/js/parse.js`) also keeps the branch, HEAD and lock, for the labels and the switcher's options (`worktreeOptions` in `web/js/labels.js`). git lists the main worktree first, then linked ones sorted by path, and lists a worktree whose folder was deleted as `prunable`.
- **Switching.** `showWorktree { path }` switches the window to a listed worktree, opening a `GitClient` for one it has no page for. It names no target.
- **Refresh.** The watcher ignores events under other worktrees nested in its folder. Through the common dir it sees every worktree's ref, `HEAD` and lock changes (`RefreshFilter`), but no other worktree's working-tree changes.
- **The state file** has one entry per page, its `repo` the worktree's top level. The shown page moves to the front when its window becomes key.

### worktree-overview

**Goal.** See what each worktree does at a glance: its branch, its work since the base branch, its uncommitted changes, how recently it changed, which files it shares with other worktrees, and whether it can be cleaned up.

**Depends on:** `repo-windows`, merged, for the worktree list, the pages and the switcher.

**Known starting points:**
- **Rows:** the branch or detached HEAD; the folder, a `.claude/worktrees/<name>` one shown as `<name>`; commits ahead of and behind the base; changed files; last activity; the branch description (`branch.<name>.description`, read with `config`); locked and prunable, from `worktree list`. The switcher's options already name each worktree by folder, branch or `detached`, and lock (`worktreeOptions`).
- **Base:** `origin/HEAD`, then `main`, then `master`. The refs reply already carries `origin/HEAD`'s target (`%(symref)`).
- **The worktree's work:** a row opens the range `heres diff --merge-base <base>` opens in that worktree: its working tree against the merge base, uncommitted changes included. Opening it switches the window to that worktree, as every open does. `showWorktree` names no target, so the row needs a request that names the range too.
- **A changes mark** on each dirty worktree's HEAD in the graph, with its count of changed files. Each worktree needs a `status` run in its folder: a `GitClient` serves one top level, and the window opens one only for a worktree it shows. `agent-provenance` and `repo-windows` left other worktrees' uncommitted changes out.
- **Overlap:** worktrees whose changed paths against the base, commits and uncommitted changes together, share a path get a warning naming the paths.
- **Cleanup hints:** merged into the base and clean, folder missing, locked, each with the git command to copy.
  - This repo squash-merges: `worktree-agent-notes` and `worktree-review-comments`, merged as #10 and #11, aren't ancestors of `main` (`merge-base --is-ancestor`). Only `worktree-agent-notes` has a gone upstream (`%(upstream:track)`); the other's remote branch still exists.
  - `merge-tree --write-tree` writes tree objects, which requests can't.
- **Last activity:** the later of the HEAD commit's date and the uncommitted files' modification times. GitCore reads a working file's size and small content, not its time.
- **`heres worktrees`** prints the overview as JSON for agents: compact by default, with a flag for more, as `agent-context` decided.

**Questions to settle:**
- How to tell a squash-merged branch is merged without writing: a gone upstream, the branch's changed files matching the base, or both.
- Live numbers: watching every worktree's folder, or computing the rows when the overview opens and on focus. Either runs a `status` per worktree.
- Where the overview lives: a toolbar popover opened from the worktree switcher (`#worktree`), or a sidebar.
- Overlap by paths only, or by overlapping hunks.
- The base of a branch cut from another feature branch.
- Whether `heres mcp` gains a tool for the overview, in a tool group of its own.

### agent-status

**Goal.** Each worktree shows what its agent is doing (working, needs the user, done, idle) and, when the user opts in, the task it was given. Sends and reviews reach the session working in their worktree.

**Depends on:** `repo-windows` and `mcp-server`, merged: the pages, and the push the routing covers.

**Known starting points:**
- `heres hook` takes only `UserPromptSubmit` and rejects other events (`hook_event_name` in `Sources/heres-cli/Hook.swift`). It reads `cwd` and matches the state file's entries by common dir. Claude Code's hook input also carries `session_id`, which the hook doesn't read yet.
- **States:** `SessionStart` and `UserPromptSubmit` mean working; `Notification` (a permission prompt, or idle input) means it needs the user; `Stop` means done, waiting for review; `SessionEnd` means gone. Check the events and their inputs against Claude Code's hook docs when planning. Statuses are kept by session id and folder in Heres' Application Support folder.
- For the new events the hook prints nothing and exits 0: a `SessionStart` hook's output enters the session's context as `UserPromptSubmit`'s does, and a `Stop` hook that exits with code 2 or prints `"decision": "block"` keeps the session going.
- Its switches are settings, as `agent-context`'s are: an `AgentSettings` key, a row in `web/js/settings-model.js` with its cost from `AgentCosts`, and a check in the hook.
- **Description:** `heres hook --describe` keeps the session's first prompt as its worktree's description. Without the flag, no prompt text is kept.
- **Scripts:** a command such as `heres status "<text>"` sets the description, for `scripts/run_plan.sh` to report its step. It runs each step as a headless session in the plan's worktree: check that hooks fire in headless sessions.
- **Routing:** `heres mcp` pushes a Send to the sessions in the sending page's worktree (`Sources/heres-cli/MCPChannel.swift`). The hook and the waits take it in any worktree of the repository, the first to ask getting it (`Sources/heres-cli/Hook.swift`). With sessions mapped to worktrees, the hook can prefer the session in the Send's worktree too, and push can fall back to the repository when no session works in that worktree.
- The README's Prompt hook section adds one `UserPromptSubmit` entry; each new event needs its own. `agent-plugin` later ships them.

**Questions to settle:**
- Whether "needs the user" also posts a macOS notification or badges the Dock icon.
- When a status expires without events, such as a session killed before `SessionEnd`.
- Agents other than Claude Code with hooks of their own.
- Whether a Send with no session in its worktree falls back to any session in the repository.
- Where statuses show besides the overview: the switcher's options, the worktree labels in the graph, the window title.

## Decided against

- **An agent panel in the app** (running `claude -p`): it duplicates the session the user already has, adds a runtime dependency, and needs a locked-down tool set to stay read-only. Send and `heres mcp` send to the existing session instead.
- **Git queries for agents** through the CLI or the MCP server (log, show, a graph export): agents run git themselves.

## Other candidates

`log-viewer/summary.md`'s out-of-scope list names further v2 candidates: file history, blame, image previews, syntax colouring and expanding diff context. `working-tree/summary.md`'s adds `-C <path>` for `heres diff`, line counts for untracked files, changes inside submodules, and Download for the uncommitted changes in a partial clone. `range-review/summary.md`'s adds picking a range in the app, marking a range within the full graph, commit ranges that follow a branch, path-limited ranges, links to working-tree ranges, Download for a working-tree range, and a shortcut for the range's toggle and close button. `agent-notes/summary.md`'s adds notes that outlast the window, several sets per window, dismissing single notes, marks for notes in the files pane and the log, links in notes, and links to note sets. `review-comments/summary.md`'s adds reviews that outlast the window or Heres, several reviews per window, threads and reopening addressed comments, editing sent comments, comments that span hunks or have no file, showing whether a review was taken, marks for comments in the files pane and the log, a list of a review's comments, and links to comments. `mcp-server/summary.md`'s adds MCP revision 2026-07-28 once Claude Code registers channels on it, HTTP transports, resource subscriptions, `structuredContent`, and applying a change to its switches in a running session. `agent-context/summary.md`'s adds `heres settings`, measuring the installed skills at runtime, a setting for the `heres` skill, a hook limit apart from the size limit, and scoping `heres selection --wait` to a repository. `agent-provenance/summary.md`'s adds per-agent logos once a vendor grants written permission, a settings UI for agent patterns and turning off a built-in agent, matching the committer, refreshing when a worktree's folder is deleted outside git, a menu command for the Agents toggle, and agent marks in the CLI, the selection report and the MCP server; its worktree list pane and other worktrees' uncommitted changes are in `worktree-overview`. `repo-windows/summary.md`'s adds a menu command or shortcut to switch worktrees, opening a worktree from its label in the graph, marking worktrees whose hidden page a background open updated, closing idle hidden pages to save memory, switching away from or refreshing a shown worktree that was removed, and showing a diff layout change in the other pages before they reload.

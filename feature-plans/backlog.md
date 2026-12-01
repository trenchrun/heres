# Plan backlog

Features agreed on but not planned yet, and the order to run them in alongside the plans already written. Each backlog entry gets its own `feature-plans/<feature-id>/` through the `plan-feature` skill. Plan each one after the plans it depends on have landed, and check its notes against the code at that point.

Names below are today's. `rebrand` renames them (`gitview` to `heres`, `gitview://` to `heres://`, and the rest of its table), and its step 1 updates this file.

## Order

| # | Feature | State | Why here |
|---|---|---|---|
| 1 | `rebrand` | Planned | Before the agent features, so their commands, link scheme, MCP server and plugin carry the final names from the start. `gitview://` links break at the rename, which is harmless only while nothing prints them. |
| 2 | `agent-pointing` | Backlog | Small, on the CLI as it is. |
| 3 | `selection-handoff` | Backlog | Small. Its Send command later carries reviews. |
| 4 | `working-tree` | Backlog | Adds `gitview diff`. |
| 5 | `range-review` | Backlog | Needs `working-tree`'s `gitview diff`. |
| 6 | `agent-notes` | Backlog | After both diff sources above exist, so line anchors are designed once for commits, uncommitted changes and ranges. |
| 7 | `review-comments` | Backlog | Joins 3 to 6. |
| 8 | `mcp-server` | Backlog | Mirrors the CLI once its agent commands are complete, and adds push. |
| 9 | `agent-plugin` | Backlog | Packages the skill, 3's hook and 8's server. |
| — | `public-release` | Planned | Any time after `rebrand`: publishes the repo and ships the Homebrew release. Before `agent-plugin`'s marketplace listing. |
| — | `agent-provenance` | Backlog | Independent: any time, its worktree part after 5. |
| — | Other candidates | Unplanned | Listed at the end. |

Planned: `feature-plans/<feature-id>/` exists and its steps haven't run.

## Uncommitted changes and ranges

`working-tree` and `range-review` are reached from one CLI subcommand, `gitview diff`, which follows `git diff`'s argument forms: with no revisions it shows the uncommitted changes (`working-tree`); with revisions it compares them (`range-review`).

### working-tree

**Goal.** Show uncommitted changes and keep them updated live, for example to watch an agent's work in progress. `gitview diff` opens them from a terminal.

**Depends on:** `cli-integration`, merged.

**Decided:** the uncommitted changes are staged, unstaged and untracked changes against HEAD, shown as one set (like JetBrains' Local Changes), not split into staged and unstaged.

**Known starting points:**
- **Out of scope until now.** v1 left out the working tree and the index (`log-viewer/summary.md`).
- **No index writes.** Status and working-tree diffs must not refresh or lock the index. The runner already sets `GIT_OPTIONAL_LOCKS=0` (`Sources/GitCore/GitRunner.swift:18`), and every command passes `core.fsmonitor=false`. Verify in a scratch repo that each new command leaves `.git/index` untouched.
- **Likely commands:** `status --porcelain=v2 -z` (or `diff-files` and `diff-index`) for the file list, `diff HEAD` for patches, and untracked files diffed as all-added. Each is a new subcommand in GitCore's allowed set.
- **Refresh.** FSEvents today watches only the git dirs. Changes in the working tree need their own watcher, debounced, with ignored paths and large repos in mind.
- **CLI.** `gitview diff` opens the window of the current directory's repo on its uncommitted changes. It joins the CLI's subcommands (`selection`, and `link` from `agent-pointing`), so a folder named `diff` opens as `gitview ./diff`. Its positional arguments are revisions (`range-review`), so it can't take the repo path as `gitview [path]` does. It reaches the app as a new `OpenTarget` URL parameter: `OpenTarget` rejects parameters it doesn't know, so the parameter must be added there.
- **Selection and skill.** The selection report needs a way to say "uncommitted" in place of a commit. The skill gains a section on `gitview diff`.

**Questions to settle:**
- Whether the uncommitted changes appear as a pseudo-commit row at the top of the log or as a mode of their own.
- How a file is selected from the CLI: `--file <path>` as with `--commit`, or `-- <path>` as with `git diff`.
- Whether `gitview diff` also takes the repo as an option (such as `-C <path>`, as git does), or only uses the current directory.
- How large or binary untracked files show.
- Merge-conflict states and submodules.
- How Follow HEAD interacts with the uncommitted changes.

### range-review

**Goal.** Review a range of commits at once, such as an agent's branch against `main`: the commits in the range, plus the combined changed files and diffs between its two ends. `gitview diff` with revisions opens it from a terminal.

**Depends on:** `working-tree`, for the `gitview diff` subcommand and for comparing the working tree with a revision.

**Known starting points:**
- **CLI and skill.** `gitview diff` takes `git diff`'s revision forms: `<a> <b>` and `<a>..<b>` compare two revisions, `<a>...<b>` compares `<b>` with the merge base of `<a>` and `<b>`, and a single `<rev>` compares the working tree with `<rev>`. Each end resolves with `GitClient.resolveCommit`. A range reaches the app as new `OpenTarget` URL parameters. The skill gains a section on ranges.
- **Diffs.** The existing `changes` and `fileDiff` requests already compare a commit against any `Parent.commit`, so a range's combined diff can reuse them with the base as the parent.
- **Log.** The range's log needs a new `LogScope` case (`log <base>..<head>`).
- **Three-dot ranges** need `merge-base`, a subcommand not yet in GitCore's allowed set.

**Questions to settle:**
- Whether the log filters to the range or highlights it within the full graph.
- Where the combined diff shows: a compare mode of the details and files panes, or a pane of its own.
- Whether a range can be picked in the UI (for example by selecting two commits), or only from the CLI.
- How `gitview selection` reports a range.

## Agent integration

An agent reaches gitview through the `gitview` command, which the `gitview` skill teaches: it opens a commit and a file, and reads the selection when the user refers to it. Both happen only when the agent calls. The entries below let the agent point at lines and speak inside gitview, let the user hand things to the agent, and give both an MCP transport.

### agent-pointing

**Goal.** An agent points at exact diff lines, can update gitview without taking focus, and cites history as `gitview://` links the user clicks.

**Depends on:** nothing new; ordered after `rebrand` for the names.

**Known starting points:**
- **Lines.** `OpenTarget` (`Sources/GitCore/OpenTarget.swift`) carries `repo`, `commit` and `file`, and rejects parameters it doesn't know; lines are a new parameter that requires `file`. The CLI gains an option for them in `CLI.parse` (`Sources/gitview-cli/CLI.swift`). The page scrolls to the lines and selects them, so the selection report (`web/js/diff-selection.js`) then lists them.
- **Focus.** Every open activates the app: the CLI sets `NSWorkspace.OpenConfiguration.activates`, and `AppDelegate.show` calls `NSApp.activate()`. A quiet option updates the window without either.
- **Links.** A clicked `gitview://open` URL already reaches `AppDelegate.application(_:open:)`, which needs an absolute repo path and a full hash. A `gitview link` subcommand, taking `open`'s arguments, prints the URL after the same checks (revision resolved to a full hash, file made repo-relative), so agents never build URLs. The skill tells the agent to cite commits, files and lines as these links.
- **Any source.** A link can come from any app or web page, checked only by `OpenTarget` and `GitClient.open`. Confirm that stays enough once links carry more parameters.

**Questions to settle:**
- Whether Claude Code renders a `gitview://` Markdown link as a clickable terminal hyperlink (OSC 8), and in which terminals; otherwise the agent prints the bare URL.
- The line syntax: a range and a side (`--lines 40-58 --side new`), or one argument (`+40-58`, `-12`).
- A quiet open when the repo has no window: open it behind the frontmost app, or do nothing.
- Whether the skill still forbids unprompted opens once they can be quiet.

### selection-handoff

**Goal.** The user hands the selection to the agent instead of waiting to be asked: a Send command in gitview, a CLI call that waits for it, and the changed selection added to each prompt.

**Depends on:** nothing new; ordered after `rebrand` for the names.

**Known starting points:**
- **Send.** A menu command with a shortcut marks the window's current selection as sent. The page reports every selection change, and `SelectionStore` (`Sources/gitview/SelectionStore.swift`) rewrites `selection.json`. A send needs a marker the CLI can see, such as a per-window send count in `SelectionSnapshot`, which is version 1 and rejects other versions.
- **`gitview selection --wait`.** Blocks until the next Send, then prints that window's selection. The state file is written atomically, so a watcher watches its folder. Agent shell calls time out (Claude Code's default is 2 minutes), so it needs a timeout with its own exit code.
- **Prompt hook.** A Claude Code `UserPromptSubmit` hook runs `gitview selection` and prints the selection of the window whose repo contains the hook's `cwd`, when it changed since that session's last prompt. The hook can keep the last output's hash per `session_id`, so the snapshot format doesn't change. "gitview isn't running." prints nothing; other errors show.
- **Skill.** Gains `--wait`, and says the selection may already be in the prompt's context.

**Questions to settle:**
- How the hook is installed before `agent-plugin`: `install.sh` adding it to the user's Claude Code settings (after asking), by hand from the README, or not until the plugin.
- Whether the hook adds every changed selection or only sent ones.
- The shortcut, and what Send shows when nothing waits for it.

### agent-notes

**Goal.** An agent speaks inside gitview: notes pinned to diff lines, and guided tours, a list of stops (commit, file, lines, note) the user steps through, for requests such as "walk me through this branch" or "how did X evolve".

**Depends on:** `agent-pointing`, for lines; `range-review`, so anchors cover commits, uncommitted changes and ranges.

**Known starting points:**
- **Read-only.** Notes and tours live in the app, never in the repo.
- **Input.** A CLI subcommand reads notes or a tour as JSON from a file or stdin, validated through GitCore like other requests (full hashes, repo paths, line numbers). The CLI hands the app a `gitview://open` URL, too small for a tour, so tours need another handoff, such as a file in Application Support that the URL names.
- **View.** Notes render under their lines in `web/js/diff-view.js`. A tour moves with the existing navigation (`web/js/navigate.js`), with a bar showing the stop, its note, and previous and next.
- **Selection.** The report gains the tour stop the user is on.

**Questions to settle:**
- How long notes and tours last: until dismissed, until the window closes, or saved per repo.
- What a note shows when its lines no longer exist, for example in uncommitted changes the agent keeps editing.
- One tour per window or several.
- Plain text or Markdown in notes; Markdown needs a small pure renderer (no dependencies).

### review-comments

**Goal.** The user reviews an agent's work in gitview and sends the review back: comments on diff lines of the uncommitted changes or a range, sent as one batch; the agent answers each and marks it addressed while the diff refreshes.

**Depends on:** `working-tree`, `range-review`, `selection-handoff` (Send) and `agent-notes` (notes under lines).

**Known starting points:**
- Comments are notes the user writes, on `agent-notes`' layer, kept in the app.
- Send Review delivers the batch as JSON (file, side, line range, the lines' text, comment) through a waiting CLI call like `selection --wait`, until `mcp-server` adds push.
- The agent replies and resolves through `agent-notes`' input.

**Questions to settle:**
- Comments on lines the agent then changes: moved by matching their text, or marked outdated as GitHub does.
- Whether a review belongs to the window, or to the uncommitted changes or range it was written on.
- Whether reviews survive a restart.
- Whether the review is part of `gitview selection` or its own subcommand.

### mcp-server

**Goal.** gitview as a Model Context Protocol server: any MCP client (Claude Code, Codex, Cursor, Claude Desktop) uses it through typed tools, and gitview can push to a running session.

**Depends on:** `review-comments`, so the CLI commands it mirrors are complete.

**Known starting points:**
- **Server.** `gitview mcp`, JSON-RPC over stdio, written on Foundation (no SDK).
- **Tools** mirror the CLI: open (lines, quiet), link, selection, notes and tours, review. Inputs validate through GitCore as the CLI's do. No git query tools (see Decided against).
- **Resources.** The selection as a resource the client subscribes to, updated by watching the state file.
- **Push.** Claude Code's channels let an MCP server send events into a running session, so Send and Send Review reach the session working in the repo without a waiting call.

**Questions to settle:**
- The state of Claude Code channels (a research preview when this entry was written): how a session opts in, and whether a custom server can be one.
- Which session receives a Send when several work in the repo or its worktrees.
- Whether `--wait` and the prompt hook stay once push works.
- Whether the server lives in the CLI target or a target of its own.

### agent-plugin

**Goal.** The agent integration ships as one Claude Code plugin: the skill, the prompt hook, the MCP server, and slash commands such as `/gitview-review`.

**Depends on:** `mcp-server`; `public-release`, for distribution.

**Known starting points:**
- `scripts/install.sh` links `skills/gitview` into `~/.claude/skills` and `$CLAUDE_CONFIG_DIR/skills`; the plugin replaces that link for users.
- The plugin calls the CLI the app bundle ships (`Contents/Helpers/gitview`), from PATH.
- Homebrew installs the app and the CLI; the plugin is added in Claude Code from a marketplace.

**Questions to settle:**
- The marketplace: the public repo itself, or a repo of its own like the tap.
- How the plugin handles an installed CLI too old for its calls.
- Whether `install.sh` keeps linking the skill for development.

### agent-provenance

**Goal.** Show which history agents wrote.

**Depends on:** nothing. Worktree labels fit after `range-review`.

**Known starting points:**
- **Badges.** Commits with a `Co-Authored-By:` trailer naming an agent get a badge and a filter (`web/js/filter.js`). The log format (`Sources/GitCore/GitCommand.swift`) carries the subject only; it gains a trailer field such as `%(trailers:key=Co-authored-by,valueonly)`.
- **Worktrees.** `worktree list --porcelain`, a new read-only subcommand, labels branches checked out in other worktrees, where parallel agents work.
- **Sessions (research).** Linking a commit to the Claude Code session that produced it, from the transcripts under `~/.claude/projects/`. Their format is internal and changes, and reading them raises privacy questions for a public app. Investigate before planning.

**Questions to settle:**
- Which trailers count as an agent, and whether that's configurable.
- Where worktrees show: in the graph's ref labels or in a list.

## Decided against

- **An agent panel in the app** (running `claude -p`): it duplicates the session the user already has, adds a runtime dependency, and needs a locked-down tool set to stay read-only. `selection-handoff` and `mcp-server` send to the existing session instead.
- **Git queries for agents** through the CLI or the MCP server (log, show, a graph export): agents run git themselves.

## Other candidates

`log-viewer/summary.md`'s out-of-scope list names further v2 candidates: file history, blame, image previews, syntax colouring and expanding diff context.

# Plan backlog

Features agreed on but not planned yet, and the order to run them in alongside the plans already written. Each backlog entry gets its own `feature-plans/<feature-id>/` through the `plan-feature` skill. Plan each one after the plans it depends on have landed, and check its notes against the code at that point.

## Order

| # | Feature | State | Why here |
|---|---|---|---|
| 1 | `range-review` | Backlog | Adds revisions to `heres diff`. |
| 2 | `agent-notes` | Backlog | After `range-review`, so line anchors are designed once for commits, uncommitted changes and ranges. |
| 3 | `review-comments` | Backlog | Joins the uncommitted changes and 1 to 2, and sends reviews the way Send sends the selection. |
| 4 | `mcp-server` | Backlog | Mirrors the CLI once its agent commands are complete, and adds push. |
| 5 | `agent-plugin` | Backlog | Packages the skill, `heres hook` and 4's server. |
| — | `public-release` | Planned | Any time: publishes the repo and ships the Homebrew release. Before `agent-plugin`'s marketplace listing. Written before `partial-clone`, `agent-pointing`, `selection-handoff` and `working-tree` merged: check its steps against them first, such as whether its Homebrew caveats show the hook entry beside the skill link. |
| — | `agent-provenance` | Backlog | Independent: any time, its worktree part after 1. |
| — | Other candidates | Unplanned | Listed at the end. |

Planned: `feature-plans/<feature-id>/` exists and its steps haven't run.

## Ranges

`heres diff` follows `git diff`'s argument forms. With no revisions it opens the uncommitted changes (`working-tree`, merged); `range-review` adds the revision forms.

### range-review

**Goal.** Review a range of commits at once, such as an agent's branch against `main`: the commits in the range, plus the combined changed files and diffs between its two ends. `heres diff` with revisions opens it from a terminal.

**Depends on:** `working-tree`, merged, for `heres diff` and the uncommitted changes.

**Known starting points:**
- **CLI and skill.** `heres diff` (`Sources/heres-cli/CLI.swift`) takes no positional arguments yet. It gains `git diff`'s revision forms: `<a> <b>` and `<a>..<b>` compare two revisions, `<a>...<b>` compares `<b>` with the merge base of `<a>` and `<b>`, and a single `<rev>` compares the working tree with `<rev>`. Each end resolves with `GitClient.resolveCommit`. A range reaches the app as new `OpenTarget` URL parameters, with rules like `uncommitted`'s: it excludes `commit`, and `file` needs a commit, `uncommitted` or a range. Line targets extend to the combined diff, with `old` numbering lines in the base. The skill's `heres diff` section gains ranges.
- **Diffs between two commits.** The existing `changes` and `fileDiff` requests already compare a commit against any `Parent.commit`, so a range's combined diff can reuse them with the base as the parent. So can the Download action, which takes the same `Parent`, when a partial clone lacks the objects.
- **The working tree against a revision.** `uncommittedDiff` takes any `parent`, and `GitCommand.uncommittedChanges(base:)` any base, but the `uncommitted` request compares with HEAD only. `parseUncommitted` (`web/js/parse.js`) keeps diff-index's entries for the paths `status` lists, which are relative to HEAD, so against another base the files that differ from it but not from HEAD would drop out: another base needs its own way to leave out touched but unchanged files. It refreshes on the `worktree` event as the Uncommitted mode does.
- **View.** The Uncommitted mode (`web/js/main.js`) shows its comparison in the details, files and diff panes while the log keeps its selection, drawn inactive (`setInactive` in `web/js/log-view.js`).
- **Log.** The range's log needs a new `LogScope` case (`log <base>..<head>`).
- **Three-dot ranges** need `merge-base`, a subcommand not yet in GitCore's allowed set.
- **Selection.** The report's `commit` and `parent`, or `uncommitted` and `parent`, already name two ends (`SelectionReport` in `Sources/GitCore/SelectionSnapshot.swift`).

**Questions to settle:**
- Whether the log filters to the range or highlights it within the full graph.
- Where the combined diff shows: a compare mode like the Uncommitted mode, or a pane of its own.
- Whether a range can be picked in the UI (for example by selecting two commits), or only from the CLI.
- How `heres selection` reports a range: whether `commit` and `parent` are enough, or it says it's a range.
- Whether untracked files show when the working tree is compared with a revision: `git diff <rev>` leaves them out; the Uncommitted mode shows them.
- Whether `heres link` prints links to a range between two commits, whose lines don't move. It prints none to the uncommitted changes, whose lines do.

## Agent integration

An agent reaches Heres through the `heres` command, which the `heres` skill teaches: it cites commits, files and lines as `heres://` links built with `heres link`, opens a commit or the uncommitted changes (`heres diff`) with a file and lines in the diff (in the background when asked), and reads the selection. Links come unprompted; opens happen only when the user asks, and reads when the user refers to the selection. The user hands the selection over with Edit ▸ Send Selection to Agent (⌘↩): each Send reaches one agent, a waiting `heres selection --wait` or, through the `heres hook` prompt hook added by hand from the README, the next prompt of a session in that repository. The entries below let the agent speak inside Heres, let the user hand reviews to the agent, and give both an MCP transport.

### agent-notes

**Goal.** An agent speaks inside Heres: notes pinned to diff lines, and guided tours, a list of stops (commit, file, lines, note) the user steps through, for requests such as "walk me through this branch" or "how did X evolve".

**Depends on:** `agent-pointing`, merged, for line targets (`LineRange`); `range-review`, so anchors cover commits, uncommitted changes and ranges.

**Known starting points:**
- **Read-only.** Notes and tours live in the app, never in the repo.
- **Input.** A CLI subcommand reads notes or a tour as JSON from a file or stdin, validated through GitCore like other requests (full hashes, repo paths, line numbers). Each anchor can name what it's on as the selection report does: `commit`, or `uncommitted`, and `parent`. The CLI hands the app a `heres://open` URL, too small for a tour, so tours need another handoff, such as a file that the URL names in Heres' Application Support folder, where `selection.json` and the CLI's `delivered/` markers already live.
- **View.** Notes render under their lines in `web/js/diff-view.js`. In the Uncommitted mode the shown diff reloads on each `worktree` event and redraws in place (`update`), so notes there are placed again on each redraw. A tour moves with the existing navigation (`web/js/navigate.js`), with a bar showing the stop, its note, and previous and next.
- **Selection.** The report gains the tour stop the user is on.

**Questions to settle:**
- How long notes and tours last: until dismissed, until the window closes, or saved per repo.
- What a note shows when its lines no longer exist, for example in uncommitted changes the agent keeps editing.
- One tour per window or several.
- Plain text or Markdown in notes; Markdown needs a small pure renderer (no dependencies).

### review-comments

**Goal.** The user reviews an agent's work in Heres and sends the review back: comments on diff lines of the uncommitted changes or a range, sent as one batch; the agent answers each and marks it addressed while the diff refreshes.

**Depends on:** `range-review` and `agent-notes` (notes under lines); `working-tree` and `selection-handoff`, merged, for the uncommitted changes and Send.

**Known starting points:**
- Comments are notes the user writes, on `agent-notes`' layer, kept in the app.
- A Send in the Uncommitted mode carries `uncommitted: true` and the compared `parent`, so a review can name what it was written on the same way.
- Send Review delivers the batch as JSON (file, side, line range, the lines' text, comment) as Send delivers the selection, until `mcp-server` adds push. A Send is a window's `sent` in `selection.json` (`SentSelection` in `Sources/GitCore/SelectionSnapshot.swift`), taken once by `heres selection --wait` or `heres hook` through a `delivered/<id>` marker (`CLI.takeSend` in `Sources/heres-cli/SendWait.swift`). A window holds one Send, so a review needs its own key or kind beside it.
- The agent replies and resolves through `agent-notes`' input.

**Questions to settle:**
- How a review longer than the hook's 9,000-character context reaches the agent: `json(within:)` drops lines from the end, which would lose comments.
- Comments on lines the agent then changes: moved by matching their text, or marked outdated as GitHub does.
- Whether a review belongs to the window, or to the uncommitted changes or range it was written on.
- Whether reviews survive a restart.
- Whether the review is part of `heres selection` or its own subcommand.

### mcp-server

**Goal.** Heres as a Model Context Protocol server: any MCP client, such as Claude Code, uses it through typed tools, and Heres can push to a running session.

**Depends on:** `review-comments`, so the CLI commands it mirrors are complete.

**Known starting points:**
- **Server.** `heres mcp`, JSON-RPC over stdio, written on Foundation (no SDK).
- **Tools** mirror the CLI: open a commit or the uncommitted changes (lines, background), link, selection and its wait, notes and tours, review. Inputs validate through GitCore as the CLI's do. No git query tools (see Decided against).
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

**Depends on:** nothing. Worktree labels fit after `range-review`.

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

`log-viewer/summary.md`'s out-of-scope list names further v2 candidates: file history, blame, image previews, syntax colouring and expanding diff context. `working-tree/summary.md`'s adds `-C <path>` for `heres diff`, line counts for untracked files, changes inside submodules, and Download for the uncommitted changes in a partial clone.

<picture>
  <source media="(prefers-color-scheme: dark)" srcset="branding/wordmark-dark.svg">
  <img src="branding/wordmark-light.svg" alt="Heres" height="72">
</picture>

A Git client for macOS.

From Latin *hērēs*, heir: every commit inherits from the ones before it.

<img src="branding/screenshots/dark.png" alt="Heres showing a repo's commit graph, a commit's changed files and a word-level diff">

## What it does

- Shows the commit graph, with a lane for each branch and the merges between them.
- Lists each commit's changed files as a tree.
- Shows their diffs, unified or side by side, with word-level changes highlighted.
- Shows the uncommitted changes (staged, unstaged and untracked, against HEAD) in a mode of their own, refreshed live as files change.
- Marks the commits an AI coding agent authored or co-authored with an agent icon, and filters the log to them with the Agents toggle.
- Labels the branches and detached HEADs checked out in other worktrees, where parallel agents often work, and lists the commits only those detached HEADs reach in the All branches log.
- Refreshes live as the repo changes.
- Writes to a repo only when you click a button or use a menu command: Fetch (remote-tracking refs, tags and objects), a fast-forward-only Pull of the checked-out branch, in a partial clone Download of a commit's missing file contents, Remove, from the worktree overview, which deletes a worktree's folder, git-ignored files included, and Clean Up, which removes worktrees and deletes local branches you've ticked. Opening a repository's window also fetches once.
- Comes with a command and a Claude Code plugin: open a commit or lines from the terminal, let an agent cite history as links that open in Heres, walk you through changes with notes in Heres, read what you've selected, and take your review of its changes.

## Build from source

Requirements: macOS 14 or later, and Command Line Tools 16 or later or Xcode 16 or later. At runtime, Heres needs git 2.36 or later, Homebrew's when installed, else Apple's; Apple's git from Command Line Tools 16 or Xcode 16 qualifies.

```
scripts/build.sh release
scripts/install.sh
```

`build.sh` builds `build/Heres.app`. `install.sh` builds it, copies it to `~/Applications`, links the `heres` command into `~/.local/bin`, and prints how to add the [Claude Code plugin](#claude-code-plugin) from the checkout.

## Usage

```
heres [--background] [path]
heres --commit <rev> [--file <path>] [--lines <n>[-<m>]] [--side old|new] [--background] [path]
heres diff [<rev> | <a> <b> | <a>..<b> | <a>...<b>] [--merge-base] [--file <path>] [--lines <n>[-<m>]] [--side old|new] [--background]
heres link [--commit <rev>] [--file <path>] [--lines <n>[-<m>]] [--side old|new] [path]
heres link diff (<a> <b> | <a>..<b> | <a>...<b>) [--merge-base] [--file <path>] [--lines <n>[-<m>]] [--side old|new]
heres notes [--background] [<file> | -]
heres selection [--all | --wait [--timeout <seconds>]]
heres review [--all | --wait [--timeout <seconds>]]
heres review reply [<file> | -]
heres worktrees [--all]
heres plugin path
```

- `heres` opens the repo containing `path`, the current directory by default. You can also open a folder from the app's File menu.
- Each repo has one window, which shows one of its worktrees at a time and keeps each worktree's view as you left it until the window closes. File ▸ Open, Open Recent, `heres`, `heres diff`, `heres notes`, a `heres://` link and the MCP server's `open` and `show_notes` open the repo's window on the folder's worktree, or switch the open one to it, and bring it to the front.
- The worktree button, at the toolbar's left before the branches, shows while the repo has more than one worktree and opens the worktree overview. A window's worktrees share its pane sizes; each keeps its own branch choice and Follow HEAD. Dragging a border in the log's header resizes the columns beside it, for every window, and double-clicking one restores the default widths.
- The footer, at the window's bottom, shows notices: results and refusals dimmed, failures in red, each in full in its tooltip. Its right side holds the tracking state, Fetch, Pull and Clean Up…, with an action's error above it.
- The overview compares each worktree with the base branch, the one `origin/HEAD` points at, else `main`, else `master`: commits ahead and behind, the files changed since the merge base, its uncommitted changes, and its last activity. Notes say when its work is in the base, squash merges included, when its upstream is gone, it's locked or its folder is missing, and which other worktrees change the same files. Clicking a row switches the window to that worktree. Review switches and opens its work since the base, uncommitted changes included, as `heres diff --merge-base <base>` does there. Remove removes a worktree you're done with, merged into the base and clean, or with its folder gone, after a sheet that names it, says that its folder is deleted, git-ignored files included, and says when a Claude Code session is open in it. Its branch stays: Clean Up deletes branches. The shown worktree can't be removed from its own page, and a locked one isn't removable: Copy copies the command that unlocks it, for you to run. One action runs at a time: while Fetch, Pull, Download, Remove or Clean Up runs, the others are disabled. The overview reloads on each refresh while it's open.
- Clean Up…, in the footer and the Repository menu, lists what you're done with, against the same base, each with a checkbox. Ticked are the linked worktrees merged into the base, clean and unlocked, those whose folder is gone, and the local branches merged into the base, squash merges included, that no remaining worktree has checked out. Under Check first, unticked, are the branches whose upstream is gone with commits the base lacks, counted, and the worktrees with an open Claude Code session, with their branches. A branch checked out in a listed worktree goes only with it, and the shown worktree can't be removed from its own page. It never lists the main worktree, `main`, `master`, the base's own branch, branches tracking the base, or locked or dirty worktrees. Clean Up removes the ticked worktrees, then deletes the ticked branches, one at a time, and shows each one's result, a deleted branch's with its last commit, so you can recreate it; the footer sums them up. Without a base, it lists only the worktrees whose folder is gone and the branches whose upstream is gone.
- Each worktree with uncommitted changes gets a label on its HEAD commit, in the log and the details pane, counting the paths `git status` lists there. The shown worktree's label follows its changes live; the other worktrees' labels update when the window comes to the front, the refs change or you press ⌘R.
- Right-clicking a commit in the log, its labels or a row of the overview shows a menu of actions on it, leaving the selection as it was. A worktree's menu, on its branch label, detached label, changes label or overview row, switches to it, reviews its work since the base, shows its uncommitted changes, copies its path or branch name, reveals it in Finder, and on an overview row removes it or copies its unlock command. A commit's menu copies its hash, subject or `heres://` link, and a branch's or tag's copies its name. Text in the details and diff panes keeps the standard menu.
- `--commit` selects a commit, any revision git understands, and `--file` shows that file's diff in it.
- `--lines` selects one line or a range, such as `40-58`, in that diff, numbered in the commit; `--side old` numbers them in the parent it's compared with. The footer says when some of them aren't in the diff, which shows only changed lines and their context.
- `--background` updates Heres without bringing it to the front, switching a window that shows another worktree. A repo without a window opens one behind the app you're in.
- `heres link` prints the `heres://` URL that opens the same target, for a link to click, without opening Heres. `heres link diff` prints the URL of a range between two commits, fixed to their hashes; uncommitted changes get no links, since their lines move.
- `heres diff` opens the current directory's repo on its uncommitted changes, with `--file`, `--lines` and `--background` as above. Its lines are numbered in the working tree; `--side old` numbers them in HEAD. The footer says when there are no uncommitted changes, or none in the file.
- `heres diff` with revisions opens a range, as `git diff` reads them: `<rev>` compares the working tree with a revision, `<a> <b>` or `<a>..<b>` compares two commits, and `<a>...<b>` compares `<b>` with the merge base of the two. `--merge-base` does the same for two revisions, or compares the working tree with the merge base of `<rev>` and HEAD, which reviews a branch's work, uncommitted changes included. An omitted side of `..` or `...` is HEAD. The toolbar shows the range in place of the branch selector: the log lists its commits, its toggle shows their combined changes, and choosing a commit or ⌘U keeps the range open until you close it. `--side old` numbers lines in the base.
- The Uncommitted toggle in the toolbar, or View ▸ Toggle Uncommitted Changes (⌘U), shows the uncommitted changes in place of a commit: each changed file once, compared between HEAD and the working tree, with its count on the toggle. The toggle, ⌘U, or choosing a commit in the log turns it off. With Follow HEAD on, a commit that moves HEAD turns it off and selects that commit, and changes appearing while HEAD is selected turn it on.
- `heres notes` shows an agent's notes in the current directory's repo. It reads a note set as JSON from a file or stdin: an optional title and up to 100 notes, in order, each on a commit, the uncommitted changes or a range, with an optional file and lines, and text in a Markdown subset. Paths are relative to the repo's top level. A new set replaces the window's set, which lasts until you close it or the window.
  ```sh
  heres notes <<'EOF'
  {"title": "How renames are parsed", "notes": [
    {"commit": "HEAD~2", "text": "Adds rename detection."},
    {"commit": "HEAD~2", "file": "web/js/parse.js", "lines": "40-58", "text": "Pairs each `R` entry with its old path."},
    {"base": "main", "commit": "HEAD", "mergeBase": true, "file": "README.md", "text": "The branch's doc change."}
  ]}
  EOF
  ```
- The notes bar, below the toolbar, shows the set's title and the current note's position, and steps through the notes, as View ▸ Previous Note (⌘[) and Next Note (⌘]) do. Stepping to a note shows it as `heres` or `heres diff` would. Each note on what the window shows appears as a card: under its last line in the diff, at the top of the diff, or under the commit's details or the summary of the changes. Clicking a card makes it the current note.
- `heres selection` prints what is selected in one window as JSON, diff lines included: the most recently focused window of the current directory's repo, in any of its worktrees, or of any repo when none of its windows is open. `--all` prints every worktree open in a window, the most recently shown first. `uncommitted` is true for a window showing the uncommitted changes, `range` for one showing a range's combined changes, and `note` holds the current note while the window shows what it is on.
- Edit ▸ Send Selection to Agent (⌘↩) sends the window's selection to an agent waiting with `heres selection --wait`, or with Heres' [Claude Code hook](#claude-code-hooks) to your next Claude Code prompt. The wait prints it once, takes no Send made before it started, and gives up after `--timeout` seconds, 600 by default, with exit status 3.
- Edit ▸ Add Comment (⇧⌘K), or Comment in the diff's header, writes a comment on the selected diff lines, all in one hunk, or on the shown file when no lines are selected. A saved comment is a draft, shown as a card beside the lines, until you send it. Cards follow their lines as the working tree changes, and say Outdated when the lines are gone. The review bar, below the notes bar, counts the comments and steps through them, as View ▸ Previous Comment (⌥⌘[) and Next Comment (⌥⌘]) do. A review lasts until you close it or its window; closing a window or quitting Heres with unsent comments asks first.
- Edit ▸ Send Review to Agent (⇧⌘↩), or Send in the review bar, numbers the drafts and sends them as one review to an agent waiting with `heres review --wait`, or with Heres' [Claude Code hook](#claude-code-hooks) to your next Claude Code prompt. `heres review` prints the reviews of the current directory's repo, in any of its worktrees, with each worktree's sent comments that have no reply yet, the most recently shown first, leaving out a review without any, and takes the latest Send of each review it prints so that the hook doesn't add it again. `--all` prints every sent comment with its reply.
- `heres review reply` is how the agent answers: it reads replies to a review's comments as JSON from a file or stdin, each with the comment's number, text and whether the comment was addressed. The review's window shows each reply on its comment's card, marked Addressed or Answered, without coming to the front.
- `heres worktrees` prints the current directory's repo's worktree overview as compact JSON, computed without the app: each worktree's path, branch, commits ahead of and behind the base, files changed since the merge base, uncommitted count, last activity and whether it's merged, with its lock, missing folder, overlaps with other worktrees and cleanup commands when it has them. `--all` adds HEAD, the merge base, the commit that merged it, the branch's description, a gone upstream and every changed path. To stay under the [size limit](#settings), it shortens the longest path lists first, keeping their counts, then leaves out the last worktrees, counting them.
- `heres selection`, `heres review` and their waits print compact JSON. A long selection leaves out its last lines to stay under the [size limit](#settings), 25,000 characters by default, and sets `truncated`; a long review leaves out its comments' quoted lines.
- `heres plugin path` prints the folder of the Claude Code plugin in the installed Heres.app, which the [marketplace](#claude-code-plugin) installs from.
- `heres --help` lists the options.

The footer shows how far the checked-out branch is ahead of and behind its upstream. Fetch (⇧⌘F) fetches all remotes; Pull (⇧⌘P) fetches, then fast-forwards the checked-out branch, and never creates a merge commit, rebases or overwrites local changes. Like `git pull`, it may then run git's automatic maintenance (`gc --auto`).

Opening a repository's window, from the app, `heres` or a link, fetches once its history has loaded, when the repository has a remote. Switching worktrees and refreshing don't. A failed fetch on open shows as a red notice in the footer, and one that changes nothing shows no notice.

In a partial clone (`git clone --filter=…`), Heres doesn't download missing contents by itself. A commit whose contents are missing shows a Download button in its changed files, which fetches what that commit needs from the remote.

Reading the uncommitted changes runs your clean filters, as `git status` does. With Git LFS, diffs turn its filter off, and status may store a changed file whose size didn't change in `.git/lfs/objects`. Heres never writes `.git/index`.

Two Claude Code skills come with Heres. `heres` loads only when you ask for Heres: to open it on something, to walk you through changes with notes, to read what you've selected or wait for a selection you send, and to fix what your review asks, replying to each comment, and when you ask about your worktrees. It holds a short core, and the agent reads the reference file for the task at hand. The [plugin](#claude-code-plugin) carries `heres`. `heres-links` has an agent cite commits, files and lines as links that open in Heres whenever it points you at specific history; it serves the [hand-added route](#without-the-plugin). In plugin sessions, unprompted links come from the MCP server's instructions instead, and follow Links unprompted in [Settings](#settings) while Place tools is on. Heres writes both skills to `skills/` in its Application Support folder at each launch. Turning off Links unprompted hides `heres-links` from Claude in new sessions, and agents then link only while `heres` is loaded. After editing a skill in the checkout, run `install.sh`: plugin sessions get it from the next session, and the linked skills once Heres relaunches.

### Claude Code plugin

The `heres` plugin connects Claude Code to Heres. In Claude Code, run:

```
/plugin marketplace add trenchrun/heres
/plugin install heres@heres
```

From a shell, `claude plugin install heres --marketplace trenchrun/heres` does both. Claude Code asks once to accept the command `heres plugin path`, which prints the plugin's folder in the installed Heres, and installs a copy of that folder. `heres` must be on the PATH Claude Code runs with.

The plugin holds:

- the `heres` skill, `/heres:heres`, which loads when you ask for Heres;
- four commands:

  | Command | Does |
  |---|---|
  | `/heres:review [focus]` | Reads your review's comments still without a reply, or asks you to press ⇧⌘↩ and waits for the review. Fixes what each comment asks and replies to each as it's done, without committing unless you ask. |
  | `/heres:walkthrough [what]` | Walks you through changes with notes in Heres: the branch's work since its base, uncommitted changes included, or what you name. |
  | `/heres:worktrees` | Summarizes the worktree overview: what each worktree holds, which overlap and which can be cleaned up. It runs a cleanup command only when you ask. |
  | `/heres:this <request>` | Does the request with what you've selected in Heres, or explains the selection. |

- the [hooks](#claude-code-hooks) that record agent status and deliver Sends;
- the [MCP server](#mcp-server), listed in `/mcp` as `plugin:heres:heres`, with tools named `mcp__plugin_heres_heres__<tool>`. `@plugin:heres:heres:heres://selection` in a prompt attaches the selection.

Updates follow Heres itself: after `brew upgrade heres` or `install.sh`, Claude Code installs the new copy in the next session.

For [push](#push), start Claude Code with `claude --dangerously-load-development-channels plugin:heres@heres`. Notices arrive as `<channel source="plugin:heres:heres">`.

#### Migrating from the hand-added setup

1. Remove Heres' hook entries from `settings.json`.
2. Run `claude mcp remove heres --scope <scope>`, with the scope you added the server in.
3. Remove the skill links `~/.claude/skills/heres` and `~/.claude/skills/heres-links`, as `install.sh` does.

Until then, the hooks run twice, each Send still arriving once, and the `heres` skill is listed twice. A hand-added server with the same command makes Claude Code skip the plugin's.

#### Uninstalling

Before removing Heres, run `claude plugin uninstall heres@heres` and `claude plugin marketplace remove heres`. Without `heres` on the PATH, each of the plugin's hook events reports an error.

### Without the plugin

For organizations that block third-party marketplaces or command sources, or to set things up by hand:

- Link the skills, which resolve once Heres has run, into `~/.claude/skills`, or `$CLAUDE_CONFIG_DIR/skills`:
  ```sh
  ln -s "$HOME/Library/Application Support/io.github.trenchrun.heres/skills/heres" ~/.claude/skills/heres
  ln -s "$HOME/Library/Application Support/io.github.trenchrun.heres/skills/heres-links" ~/.claude/skills/heres-links
  ```
- Merge the hooks into `~/.claude/settings.json`, or `$CLAUDE_CONFIG_DIR/settings.json`:

  ```json
  {
    "hooks": {
      "SessionStart": [{ "hooks": [{ "type": "command", "command": "heres hook" }] }],
      "UserPromptSubmit": [{ "hooks": [{ "type": "command", "command": "heres hook" }] }],
      "PreToolUse": [{ "matcher": "AskUserQuestion", "hooks": [{ "type": "command", "command": "heres hook" }] }],
      "PermissionRequest": [{ "hooks": [{ "type": "command", "command": "heres hook" }] }],
      "PostToolUse": [{ "hooks": [{ "type": "command", "command": "heres hook" }] }],
      "PostToolUseFailure": [{ "hooks": [{ "type": "command", "command": "heres hook" }] }],
      "Notification": [{ "matcher": "idle_prompt", "hooks": [{ "type": "command", "command": "heres hook" }] }],
      "Stop": [{ "hooks": [{ "type": "command", "command": "heres hook" }] }],
      "SessionEnd": [{ "hooks": [{ "type": "command", "command": "heres hook" }] }]
    }
  }
  ```

  Run `heres hook` as the command itself, or from a shell: Heres finds the session's Claude Code process above the hook, and a wrapper program that isn't a shell hides it.
- Add the MCP server for every project:
  ```sh
  claude mcp add --scope user heres -- heres mcp
  ```

`heres` must be on the PATH Claude Code runs with; otherwise give its full path, such as `~/.local/bin/heres`, in the hooks and the server.

### Claude Code hooks

Heres' Claude Code hooks record each session's status: idle, working, needs you or done, in the worktree it works in, with its task when one is known. Each session has a record in `sessions/` in Heres' Application Support folder until it ends. Recording doesn't need Heres to be running.

On `UserPromptSubmit`, the hook also delivers what you send: a selection or a review you send reaches the next prompt you submit in the Claude Code session working in the worktree you sent it from. When no session works there, it reaches the next prompt in any session of the repository. Either way, an agent waiting with `heres selection --wait` or `heres review --wait`, or `heres review`, may take it first. Each Send arrives once, and expires after 30 minutes. A review too long for the prompt arrives without its quoted lines, or as a pointer to `heres review`. Turning off Prompt hook in [Settings](#settings) stops its delivery: `heres hook` adds nothing, and a Send reaches only an agent waiting for it, or `heres review`.

The [plugin](#claude-code-plugin) adds the hooks, and [Without the plugin](#without-the-plugin) shows them for `settings.json`.

`HERES_TASK` in the environment `claude` starts with names the session's task, such as `HERES_TASK="Fix the lane colours" claude`.

### Agent status

With the [plugin](#claude-code-plugin), or the [hooks](#without-the-plugin) set up by hand, the toolbar shows what the shown worktree's Claude Code session is doing, after the worktree button: its state and how long it has been in it, such as "Needs you · 4 min", and how many other worktrees need you. Its tooltip gives the session's task, when its state began and its last activity, and the number of sessions when several work in the worktree; the most urgent shows, needs you first, then working, done and idle. Each row of the worktree overview shows its worktree's state. The status hides while no worktree of the repository has a session.

A session's status goes once its Claude Code process exits, or, when the hook couldn't find the process, 12 hours after its last event; Heres then deletes its record. Claude Code reports no interrupt, so a session you stop with Esc shows working until its next event. With Dock badge on in [Settings](#settings), the Dock icon counts the sessions that need you, in every repository.

### MCP server

`heres mcp` serves Heres' agent commands as Model Context Protocol tools over stdio, for any MCP client, such as Claude Code, Cursor or Codex. The [plugin](#claude-code-plugin) adds it to Claude Code, or [add it by hand](#without-the-plugin). Other clients add a stdio server whose command is `heres mcp` in their own config, with the full path when `heres` isn't on their PATH.

A tool works in the repository containing its `repo` argument, a folder. Without one, it works in `CLAUDE_PROJECT_DIR`, which Claude Code sets to the session's project, or else in the folder the client starts the server in. Files are paths relative to the repository's top level.

| Tool | Does |
|---|---|
| `open` | Opens Heres on a commit, the uncommitted changes or a range, with a file and lines in its diff, as `heres` and `heres diff` do, or on the repository itself. |
| `link` | Returns the `heres://open` URLs of up to 100 commits, ranges, files or lines, as `heres link` does, for the agent to cite as links. |
| `show_notes` | Shows a set of notes in Heres, as `heres notes` does. |
| `read_selection` | Returns what is selected in the repository's most recently focused window, or in every worktree open in a window, as `heres selection [--all]` does. |
| `wait_for_selection` | Waits for the next selection you send with ⌘↩ and returns it, as `heres selection --wait` does. |
| `read_reviews` | Returns the repository's reviews with their comments still without a reply, or every comment, and takes their Sends, as `heres review [--all]` does. |
| `wait_for_review` | Waits for the next review you send for the repository with ⇧⌘↩ and returns it, as `heres review --wait` does. |
| `reply_to_review` | Shows replies on a review's comments, as `heres review reply` does. |
| `read_worktrees` | Returns the repository's worktree overview, compact or with every field, as `heres worktrees [--all]` does. |
| `take_send` | Takes the selection or review a channel notice names and returns it, as a wait does; see [Push](#push). |

The tools take a place as a note does, and check it as `heres notes` does. Their output is the CLI's, within the same [settings](#settings).

A wait takes only a Send made after it starts, and gives up after its `timeout`, 600 seconds by default. Claude Code moves a call still running after 2 minutes to the background, so a wait doesn't hold up the session; a wait reports progress every minute, so the client doesn't end it as idle. A wait the client cancels takes nothing.

The server also offers the selection as the resource `heres://selection`, as `read_selection` returns it. In Claude Code, `@heres:heres://selection` in a prompt attaches it from a hand-added server, and `@plugin:heres:heres:heres://selection` from the plugin's.

[Settings](#settings) turn off push and each group of tools: the place tools, `open`, `link` and `show_notes`; the selection tools, `read_selection`, `wait_for_selection` and the resource; the review tools, `read_reviews`, `wait_for_review` and `reply_to_review`; and the worktree tools, `read_worktrees`. The server lists only the groups left on, and its instructions, which tell the agent when to use each tool, leave out the rest. Its instructions have the agent cite links unprompted only while Links unprompted is on. The server reads these settings when a session starts it, so a change applies to new sessions.

#### Push

The server can also tell a Claude Code session of each selection or review you send, the moment you press ⌘↩ or ⇧⌘↩, without a waiting call or a prompt. It uses Claude Code's channels, a research preview in Claude Code 2.1.80 or later, for interactive sessions only. The plugin's server is a channel only in a session started with the first flag below, and a server you added yourself only with the second:

```sh
claude --dangerously-load-development-channels plugin:heres@heres
claude --dangerously-load-development-channels server:heres
```

Notices arrive as `<channel source="plugin:heres:heres">` from the plugin's server, and as `<channel source="heres">` from a hand-added one. `server:` finds the server by its name among those added with `claude mcp add` or listed in a project's `.mcp.json`; a server given with `--mcp-config` isn't found. In Team and Enterprise organizations, an admin must turn channels on first.

Such sessions hear of each Send from the worktree they work in, and of Sends from the repository's worktrees where no session works: each gets a notice naming the Send, and calls `take_send` to read it. The first session to take a Send gets it, and the others are told it was taken. A session follows the worktree it works in, as its hooks record it. Without the flag, a Send reaches the prompt hook, a wait or `read_reviews`, as before. So it does with Push notices turned off in Settings, which leaves out the channel and `take_send`.

### Agent commits

A commit is an agent commit when its author, or a `Co-authored-by` trailer in its message, matches a known agent or one of your patterns. The log shows the agent icon before its author's name, and hovering the icon names each agent and the identity it matched. The details pane lists them in an Agent row. The Agents toggle, beside the search field, shows only agent commits, combined with any search text; it shows while the log has an agent commit.

Heres knows these agents, ignoring case:

| Agent | Matches |
|---|---|
| Claude | email `noreply@anthropic.com` |
| Codex | email `noreply@openai.com` |
| Copilot | name `copilot-swe-agent[bot]`, or an email ending in `+copilot@users.noreply.github.com` |
| Cursor | name `Cursor Agent`, or name `Cursor` with an email ending in `@cursor.com` |
| Aider | an author name ending in ` (aider)`, or a co-author name starting with `aider (` |
| Jules | name `google-labs-jules[bot]`, or an email containing `google-labs-jules[bot]@` |
| Devin | name `devin-ai-integration[bot]`, or an email containing `devin-ai-integration[bot]@` |

Each rule applies to the author and to the co-authors, unless it names one of them.

The multi-valued git config key `heres.agent` adds agents, from any config file git reads for the repo. A value containing `@` matches the email, and any other value the name. `*` matches any run of characters, the value must match the whole email or name, and case is ignored. Such an agent is named after the matched identity's name, or its email when the name is empty. A value that would match everyone, such as `*`, is ignored, and the footer says so.

```sh
git config --global --add heres.agent '*@agents.corp.example'
git config --add heres.agent 'Corp Bot*'
```

A change to `heres.agent` shows after ⌘R, or after the next change to the repo's refs.

### Settings

Heres shows its settings at first launch, and Heres ▸ Settings… (⌘,) opens them again. They choose what Heres adds to an agent's context, and each change applies as you make it. Each setting shows how much of an agent's context it frees, at most, when turned off or lowered.

- **Links unprompted**, on by default: agents cite commits, files and lines as links that open in Heres without being asked. It costs a short description in every session, the linking skill's or a line of the MCP server's instructions in plugin sessions, and the linking skill each time an agent cites history. Off, agents link only when you ask for Heres, from new sessions on.
- **Prompt hook**, on by default: a selection or review you send reaches your next prompt to an agent in that repository. It costs only what you send, within the size limit. Off, a Send reaches only an agent waiting for one, or `heres review`.
- **Size limit**, 25,000 characters by default, or 12,000 or 6,000: the most Heres hands an agent at once, in a read of the selection, reviews or worktrees, or a Send in a prompt. It costs up to the chosen limit, per read or Send. Lower, the selection keeps its first lines, reviews drop quoted lines first and never drop comments, and the worktree overview shortens its path lists before leaving out worktrees.
- **Quoted lines in reviews**, on by default: each review comment carries the diff lines it is on, as you saw them. Its cost grows with the lines quoted, within the size limit. Off, comments carry their line numbers only, and agents read the files, where the lines may have moved.

The MCP server section holds five switches for [`heres mcp`](#mcp-server), each on by default and applying to new sessions:

- **Push notices**: sessions that load the server as a channel hear of each Send from their worktree, or from a worktree no session works in. It costs the `take_send` tool in each session that loads the server, and a short notice per Send. Off, Sends reach the prompt hook, the waits and the read tools.
- **Place tools**, **Selection tools**, **Review tools** and **Worktree tools**: each group's tools. Each costs its tools' definitions in each session that loads the server, less when the client defers tool definitions. Off, the group isn't listed, and agents use the `heres` commands. With Place tools off, plugin sessions link only when you ask for Heres.

The server's instructions are in each session that loads it, without the parts of the groups turned off.

The Agent status section holds three switches for [Agent status](#agent-status), which cost no agent context:

- **Agent status**, on by default: Heres shows each worktree's session, and a Send reaches the session working in its worktree first. Off, the hook records nothing, Heres shows no statuses and deletes the records, and a Send reaches the next prompt in any worktree of the repository.
- **Task descriptions**, off by default: a session's first prompt is its task, in the status's tooltip, kept until the session ends. Off, only a task named with `HERES_TASK` shows: Heres hides kept prompts at once, and the hook drops each at its session's next event.
- **Dock badge**, off by default: the Dock icon counts the sessions that need you.

Heres keeps them in `settings.json` in its Application Support folder, `~/Library/Application Support/io.github.trenchrun.heres`, and the `heres` command reads it on each run. When the file can't be read, `heres selection`, `heres review`, `heres worktrees`, the hook and the MCP server's reads stop with an error naming the setting, the MCP server lists its tools as by default, Heres shows no agent statuses, and Settings offers Reset to Defaults.

## Development

- Tests: `swift test` and `node --test 'web/test/**/*.test.js'` (Node 22 or later).
- `scripts/dev.sh` serves the web UI in a browser on recorded fixtures, without building the app.
- `swift run make-fixtures` re-records those fixtures after a change to the git commands.
- `swift run make-fixtures --from <repo>` records a real repo into `web/dev-fixtures/` (not committed), shown with `?mock=<name>`.
- `claude --plugin-dir build/Heres.app/Contents/Resources/plugin` loads the built plugin for one session. Not beside an installed `heres` plugin: two plugins of the same name register one set of hooks.

A Swift shell runs a fixed set of git commands and hosts the web UI (`web/`) in a WKWebView; the UI parses git's output, lays out the graph and renders the views. `CLAUDE.md` describes the architecture and its rules, and `feature-plans/` holds the implementation plans.

## Support

If Heres is useful to you, you can [sponsor its development on GitHub](https://github.com/sponsors/trenchrun).

## License

[MIT](LICENSE).

Git is a trademark of Software Freedom Conservancy; Heres is not affiliated with the Git project.

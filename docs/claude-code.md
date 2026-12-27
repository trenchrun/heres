# Claude Code

Heres works with Claude Code through its plugin, or through skills, hooks and an MCP server you add by hand.

Two Claude Code skills come with Heres. `heres` loads only when you ask for Heres: to open it on something, to walk you through changes with notes, to read what you've selected or wait for a selection you send, and to fix what your review asks, replying to each comment, and when you ask about your worktrees. It holds a short core, and the agent reads the reference file for the task at hand. The [plugin](#claude-code-plugin) carries `heres`. `heres-links` has an agent cite commits, files and lines as links that open in Heres whenever it points you at specific history; it serves the [hand-added route](#without-the-plugin). In plugin sessions, unprompted links come from the MCP server's instructions instead, and follow Links unprompted in [Settings](settings.md) while Place tools is on. Heres writes both skills to `skills/` in its Application Support folder at each launch. Turning off Links unprompted hides `heres-links` from Claude in new sessions, and agents then link only while `heres` is loaded. After editing a skill in the checkout, run `install.sh`: plugin sessions get it from the next session, and the linked skills once Heres relaunches.

## Claude Code plugin

The `heres` plugin connects Claude Code to Heres. In Heres, open Heres ▸ Settings… and click Connect… in the Claude Code row of [Setup](settings.md#setup). A sheet says what will change: Claude Code adds the `heres` marketplace from GitHub when it isn't added yet, installs the plugin for all projects, and runs the plugin's command, which links it to this copy of Heres. Heres accepts only the command the sheet showed. When Heres doesn't find a `claude` command, Copy Commands copies `/plugin marketplace add trenchrun/heres` and `/plugin install heres@heres`: enter them one at a time in a Claude Code session, and accept the plugin's command when Claude Code shows it.

From Claude Code, run:

```
/plugin marketplace add trenchrun/heres
/plugin install heres@heres
```

From a shell, `claude plugin install heres --marketplace trenchrun/heres` does both. Claude Code asks once to accept the marketplace's command, which prints the plugin's folder in the installed Heres:

```
PATH="$PATH:/Applications/Heres.app/Contents/Helpers:$HOME/Applications/Heres.app/Contents/Helpers" heres plugin path
```

It runs the `heres` on Claude Code's PATH, else the one in Heres in `/Applications`, then in `~/Applications`. Claude Code installs the plugin in link mode, as links into that folder. The plugin's hooks and server follow the links and run the `heres` inside the same app, so `heres` needn't be on the PATH Claude Code runs with. Outside an app, as with `claude --plugin-dir plugin` in a checkout, they run `heres` from PATH.

A plugin installed before link mode is a copy that runs `heres` from PATH. Claude Code stops updating it until you accept the changed command once, with `claude plugin update heres@heres` or Reconnect… in Settings.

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
- the [MCP server](mcp.md), listed in `/mcp` as `plugin:heres:heres`, with tools named `mcp__plugin_heres_heres__<tool>`. `@plugin:heres:heres:heres://selection` in a prompt attaches the selection.

Updates follow Heres itself: after `brew upgrade heres` or `install.sh`, new sessions load the updated app's plugin through its links.

For [push](mcp.md#push), start Claude Code with `claude --dangerously-load-development-channels plugin:heres@heres`. Notices arrive as `<channel source="plugin:heres:heres">`.

### The Claude app's Code tab

The Code tab of Claude's desktop app runs its own Claude Code, which reads the same settings and plugins. Its local sessions get the plugin you connected: Heres shows their status, a Send reaches their next prompt, and the skill and tools read your review and reply to it.

### Migrating from the hand-added setup

1. Remove Heres' hook entries from `settings.json`.
2. Run `claude mcp remove heres --scope <scope>`, with the scope you added the server in.
3. Remove the skill links `~/.claude/skills/heres` and `~/.claude/skills/heres-links`, as `install.sh` does.

Until then, the hooks and the MCP server run twice, each Send still arriving once, and the `heres` skill and Heres' tools are listed twice.

### Uninstalling

Before removing Heres, run `claude plugin uninstall heres@heres` and `claude plugin marketplace remove heres`. Without the app it was installed from or `heres` on the PATH, each of the plugin's hook events reports an error.

## Without the plugin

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
      "PostToolUse": [{ "hooks": [{ "type": "command", "command": "heres hook" }] }],
      "PostToolUseFailure": [{ "hooks": [{ "type": "command", "command": "heres hook" }] }],
      "Notification": [{ "matcher": "idle_prompt|permission_prompt", "hooks": [{ "type": "command", "command": "heres hook" }] }],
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

## Claude Code hooks

Heres' Claude Code hooks record each session's status: idle, working, needs you or done, in the worktree it works in, with its task when one is known. Each session has a record in `sessions/` in Heres' Application Support folder until it ends. Recording doesn't need Heres to be running.

On `UserPromptSubmit`, the hook also delivers what you send: a selection or a review you send reaches the next prompt you submit in the Claude Code session working in the worktree you sent it from. When no session works there, it reaches the next prompt in any session of the repository. Either way, an agent waiting with `heres selection --wait` or `heres review --wait`, or `heres review`, may take it first. Each Send arrives once, and expires after 30 minutes. A review arrives with the instructions its repository's [mode](settings.md#modes) turns on. A review too long for the prompt arrives without its quoted lines, or as a pointer to `heres review`. Turning off Prompt hook in [Settings](settings.md) stops its delivery: `heres hook` adds nothing, and a Send reaches only an agent waiting for it, or `heres review`.

While Screenshots is on in [Settings](settings.md), a comment on rendered text or a website page names a screenshot in `screenshots/` in Heres' Application Support folder, which the agent reads before fixing the comment. That folder is outside the session's working directories, so in the default permission mode Claude Code asks before the read; auto mode doesn't. A comment's `picture`, a picture you added, is in the same folder, so reading it asks the same way.

On `SessionStart`, when a session starts, after `/clear` and after compaction, but not when it resumes, the hook adds the instructions the session's repository's [mode](settings.md#modes) turns on, even with Heres not running: Task commits' asks for a commit after each task, and Version notes' asks the agent, after committing a task that changes what an app's screens, an email, a bot's messages or a server's responses show or do, to keep screenshots, examples and the results of its checks with the commit, with `heres notes --keep`, for Heres to show with that version. With both on, Task commits' comes first. A change to the mode applies to new sessions. A Claude Code session with only the [MCP server](mcp.md) added doesn't get them.

The [plugin](#claude-code-plugin) adds the hooks, and [Without the plugin](#without-the-plugin) shows them for `settings.json`.

`HERES_TASK` in the environment `claude` starts with names the session's task, such as `HERES_TASK="Fix the lane colours" claude`.

## Cloud sessions

Claude Code's cloud sessions, from claude.ai, the desktop app or a phone, run without your plugins and hooks, so Heres works with them through the repository:

1. In Heres ▸ Settings…, under [Setup](settings.md#setup), click Copy Setup Message and paste the message into a cloud session. Claude adds a Cloud sessions section to the repository's `CLAUDE.md` and pushes it. Merge that branch: sessions load the `CLAUDE.md` of the branch they start from.
2. A new session then commits and pushes after each task, with messages in plain words. After a fetch, its branch is a draft on Product mode's timeline, with [Online drafts](settings.md#modes) on, and a remote branch in the commit graph.
3. Comment on its changes and press Send Review (⇧⌘↩). With [Cloud sessions](settings.md#modes) on, the button reads "Send 2 comments to Claude (cloud)", and the comments go to the session that made the version. Heres sends them with the `claude` command on your Mac, which needs to be signed in, with `claude auth login`, to the account that has the session. Claude makes the changes, pushes them, and answers each comment with a line in the commit that makes its change, which Heres shows on the comment [after the next fetch](cli.md).

When Heres can't send them:

- Without the `claude` command, or when a comment has a picture you added, the button reads Copy and Open Session. It copies the comments as a message and opens the session in your browser, for you to paste there. The footer then copies the pictures, to paste after the message.
- When a send fails, such as while you're signed out or offline, the comments stay drafts, and the footer gives Claude Code's reason and offers Copy and Open Session. When the comments may have arrived, it offers Open Session, to check before you send again.
- When the session is gone, archived or someone else's, the next Send Review gives its comments to agents on this Mac.

Cloud sessions have no agent status in Heres, and they can't keep screenshots or examples with a version.

## Agent status

With the [plugin](#claude-code-plugin), or the [hooks](#without-the-plugin) set up by hand, the toolbar shows what the shown worktree's Claude Code session is doing, after the worktree button: its state and how long it has been in it, such as "Needs you · 4 min", and how many other worktrees need you. Its tooltip gives the session's task, when its state began and its last activity, and the number of sessions when several work in the worktree; the most urgent shows, needs you first, then working, done and idle. Each row of the worktree overview shows its worktree's state. The status hides while no worktree of the repository has a session.

A session's status goes once its Claude Code process exits, or, when the hook couldn't find the process, 12 hours after its last event; Heres then deletes its record. Claude Code reports no interrupt, so a session you stop with Esc shows working until its next event. With Dock badge on in [Settings](settings.md), the Dock icon counts the sessions that need you, in every repository.

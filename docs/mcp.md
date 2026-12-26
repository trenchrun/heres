# MCP server

`heres mcp` serves Heres' agent commands as Model Context Protocol tools over stdio, for any MCP client, such as Claude Code, Cursor or Codex. The [plugin](claude-code.md#claude-code-plugin) adds it to Claude Code, or [add it by hand](claude-code.md#without-the-plugin). Other clients add a stdio server whose command is `heres mcp` in their own config, with the full path when `heres` isn't on their PATH.

A tool works in the repository containing its `repo` argument, a folder. Without one, it works in `CLAUDE_PROJECT_DIR`, which Claude Code sets to the session's project, or else in the folder the client starts the server in. Files are paths relative to the repository's top level.

| Tool | Does |
|---|---|
| `open` | Opens Heres on a commit, the uncommitted changes or a range, with a file and lines in its diff, as `heres` and `heres diff` do, or on the repository itself. |
| `link` | Returns the `heres://open` URLs of up to 100 commits, ranges, files or lines, as `heres link` does, for the agent to cite as links. |
| `show_notes` | Shows a set of notes in Heres, as `heres notes` does. |
| `keep_notes` | Keeps a set of notes with a commit, as `heres notes --keep` does, with each `image` an absolute path. Listed only while the repository's mode has Version notes on. |
| `read_selection` | Returns what is selected in the repository's most recently focused window, or in every worktree open in a window, as `heres selection [--all]` does. |
| `wait_for_selection` | Waits for the next selection you send with ⌘↩ and returns it, as `heres selection --wait` does. |
| `read_reviews` | Returns the repository's reviews with their comments still without a reply, leaving out those sent to a Claude cloud session, or every comment, and takes their Sends, as `heres review [--all]` does. |
| `read_screenshot` | Returns a review comment's screenshot, or the picture the user added, as a JPEG image. |
| `wait_for_review` | Waits for the next review you send for the repository with ⇧⌘↩ and returns it, as `heres review --wait` does. |
| `reply_to_review` | Shows replies on a review's comments, as `heres review reply` does. |
| `read_worktrees` | Returns the repository's worktree overview, compact or with every field, as `heres worktrees [--all]` does. |
| `take_send` | Takes the selection or review a channel notice names and returns it, as a wait does; see [Push](#push). |

The tools take a place as a note does, and check it as `heres notes` does. Their output is the CLI's, within the same [settings](settings.md) and the repository's [mode](settings.md#modes).

A review's comments made in a rendered view carry `quote`, `side`, `page`, `element` and `screenshot`, and those made in a file view `sheet`, `range`, `values`, `setting`, `cell`, `cellId`, `paragraph`, `pdfPage` or `slide`, as [`heres review`](cli.md) prints them. Any comment may carry `picture`, a picture you added. A comment sent to a Claude cloud session carries `session`, the session's id. The server's instructions have the agent find such a comment by its quote's text or its place in the file and look at its screenshot and its picture: by reading the file, or, for an agent that can't read Heres' folder, with `read_screenshot`, which returns the picture when called with `picture`. That tool returns the image as a JPEG of at most 100,000 bytes, at a smaller size when it doesn't fit, and reads only PNGs in Heres' screenshots folder, named as Heres names them.

A wait takes only a Send made after it starts, and gives up after its `timeout`, 600 seconds by default. Claude Code moves a call still running after 2 minutes to the background, so a wait doesn't hold up the session; a wait reports progress every minute, so the client doesn't end it as idle. A wait the client cancels takes nothing.

The server also offers the selection as the resource `heres://selection`, as `read_selection` returns it. In Claude Code, `@heres:heres://selection` in a prompt attaches it from a hand-added server, and `@plugin:heres:heres:heres://selection` from the plugin's.

[Settings](settings.md) turn off push and each group of tools: the place tools, `open`, `link`, `show_notes` and `keep_notes`; the selection tools, `read_selection`, `wait_for_selection` and the resource; the review tools, `read_reviews`, `read_screenshot`, `wait_for_review` and `reply_to_review`; and the worktree tools, `read_worktrees`. The server lists only the groups left on, and its instructions, which tell the agent when to use each tool, leave out the rest. Its instructions have the agent cite links unprompted only while Links unprompted is on. The server reads these settings when a session starts it, so a change applies to new sessions.

For clients other than Claude Code, which takes them from the [hook](claude-code.md#claude-code-hooks), the server's instructions also carry Task commits' and Version notes' instructions, each on its own line in that order, when the repository of the folder it starts in has them on in its [mode](settings.md#modes). Version notes' asks the agent to keep screenshots, examples and check results with a task's commit, with `keep_notes`, when the task changes what software shows or does beyond what Heres shows itself. For every client, the server lists `keep_notes` only while that repository's mode has Version notes on and the place tools are on. The server reads the mode when a session starts it, so a change applies to new sessions.

## Reviews without a project folder

Tell the agent "Check my Heres comments", and it calls `read_reviews`. Without `repo`, `read_reviews` and `wait_for_review` work in the repository of the session's folder when it is in one. Otherwise, `read_reviews` reads the repository of the most recently focused Heres window whose review has the comments asked for, and `wait_for_review` takes the next review you send from any window, with that repository's [mode](settings.md#modes) instructions. The other tools and `heres review` are unchanged.

## Claude's desktop app

Claude's desktop app, its chat and Cowork, known by its `clientInfo.name`, `claude-ai`, or `local-agent-mode-` and the extension's name for the agent that runs its conversations, starts the server without a project folder, ends a tool call after 240 seconds and has no channels. So the server offers it neither wait tool, `wait_for_selection` and `wait_for_review`, nor [push](#push), and its review tools ignore the folder the app starts the server in, as above. Its instructions leave out what it isn't offered.

## The Claude app

Heres carries `Heres.mcpb`, an MCP Bundle that Claude's desktop app installs as an extension, so Claude's chat can use Heres' tools. With Heres in `/Applications` or `~/Applications`, click Add to Claude App… in the Claude app row of [Setup](settings.md#setup), or open it with the Claude app:

```sh
open -a Claude /Applications/Heres.app/Contents/Resources/Heres.mcpb
```

Claude's window shows the extension and asks before installing it. The extension runs `heres mcp` from the Heres in `~/Applications`, else in `/Applications`, so it follows the app's updates. With Heres in neither, its server stops with an error saying to move Heres.app to the Applications folder and restart Claude. Remove it in Claude's Settings ▸ Extensions.

In a Claude conversation with a folder, which runs on the Mac and edits the folder's files, "Check my Heres comments" reads your review and the comments' screenshots, and the agent's replies show on the comments. Heres sees the agent's work only from the files it changes. Whether the extension alone reaches Cowork is untested; the roadmap's [Agents outside the Claude Code CLI](modes-roadmap.md#agents-outside-the-claude-code-cli) has what a Cowork task did.

## Push

The server can also tell a Claude Code session of each selection or review you send, the moment you press ⌘↩ or ⇧⌘↩, without a waiting call or a prompt. It uses Claude Code's channels, a research preview in Claude Code 2.1.80 or later, for interactive sessions only. The plugin's server is a channel only in a session started with the first flag below, and a server you added yourself only with the second:

```sh
claude --dangerously-load-development-channels plugin:heres@heres
claude --dangerously-load-development-channels server:heres
```

Notices arrive as `<channel source="plugin:heres:heres">` from the plugin's server, and as `<channel source="heres">` from a hand-added one. `server:` finds the server by its name among those added with `claude mcp add` or listed in a project's `.mcp.json`; a server given with `--mcp-config` isn't found. In Team and Enterprise organizations, an admin must turn channels on first.

Such sessions hear of each Send from the worktree they work in, and of Sends from the repository's worktrees where no session works: each gets a notice naming the Send, and calls `take_send` to read it. The first session to take a Send gets it, and the others are told it was taken. A session follows the worktree it works in, as its hooks record it. Without the flag, a Send reaches the prompt hook, a wait or `read_reviews`, as before. So it does with Push notices turned off in Settings, which leaves out the channel and `take_send`.

# Settings

Heres shows its settings at first launch, and Heres ▸ Settings… (⌘,) opens them again. They choose what Heres adds to an agent's context, and each change applies as you make it. Each setting shows how much of an agent's context it frees, at most, when turned off or lowered.

- **Links unprompted**, on by default: agents cite commits, files and lines as links that open in Heres without being asked. It costs a short description in every session, the linking skill's or a line of the MCP server's instructions in plugin sessions, and the linking skill each time an agent cites history. Off, agents link only when you ask for Heres, from new sessions on.
- **Prompt hook**, on by default: a selection or review you send reaches your next prompt to an agent in that repository. It costs only what you send, within the size limit. Off, a Send reaches only an agent waiting for one, or `heres review`.
- **Size limit**, 25,000 characters by default, or 12,000 or 6,000: the most Heres hands an agent at once, in a read of the selection, reviews or worktrees, or a Send in a prompt. It costs up to the chosen limit, per read or Send. Lower, the selection keeps its first lines, reviews drop quoted lines first and never drop comments, and the worktree overview shortens its path lists before leaving out worktrees.
- **Quoted lines in reviews**, on by default: each review comment carries the diff lines it is on, as you saw them. Its cost grows with the lines quoted, within the size limit. Off, comments carry their line numbers only, and agents read the files, where the lines may have moved.

The MCP server section holds five switches for [`heres mcp`](mcp.md), each on by default and applying to new sessions:

- **Push notices**: sessions that load the server as a channel hear of each Send from their worktree, or from a worktree no session works in. It costs the `take_send` tool in each session that loads the server, and a short notice per Send. Off, Sends reach the prompt hook, the waits and the read tools.
- **Place tools**, **Selection tools**, **Review tools** and **Worktree tools**: each group's tools. Each costs its tools' definitions in each session that loads the server, less when the client defers tool definitions. Off, the group isn't listed, and agents use the `heres` commands. With Place tools off, plugin sessions link only when you ask for Heres.

The server's instructions are in each session that loads it, without the parts of the groups turned off.

The Agent status section holds three switches for [Agent status](claude-code.md#agent-status), which cost no agent context:

- **Agent status**, on by default: Heres shows each worktree's session, and a Send reaches the session working in its worktree first. Off, the hook records nothing, Heres shows no statuses and deletes the records, and a Send reaches the next prompt in any worktree of the repository.
- **Task descriptions**, off by default: a session's first prompt is its task, in the status's tooltip, kept until the session ends. Off, only a task named with `HERES_TASK` shows: Heres hides kept prompts at once, and the hook drops each at its session's next event.
- **Dock badge**, off by default: the Dock icon counts the sessions that need you.

Heres keeps them in `settings.json` in its Application Support folder, `~/Library/Application Support/io.github.trenchrun.heres`, and the `heres` command reads it on each run. When the file can't be read, `heres selection`, `heres review`, `heres worktrees`, the hook and the MCP server's reads stop with an error naming the setting, the MCP server lists its tools as by default, Heres shows no agent statuses, and Settings offers Reset to Defaults.

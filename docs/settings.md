# Settings

The setup assistant opens at first launch, and Heres ▸ Settings… (⌘,) opens the settings. They hold the setup, the modes and their tools, then what Heres adds to an agent's context, and each change applies as you make it.

## Setup assistant

The setup assistant opens at launch for a first launch, while no default mode is chosen, or while git is missing, and Heres ▸ Setup Assistant… opens it at any time. While it shows, launch shows no Open panel. Its steps, each shown only when it applies:

- **Mode**, while no default mode is chosen: how you will use Heres. The mode you choose becomes the default. Closing the window without choosing asks again at the next launch.
- **Where Heres runs from**, while that place won't stay.
- **Git**, while git is missing, with Skip for Now.
- **Claude Code**, unless the assistant opened for missing git: Connect…, with Not Now.
- **Done**: Open Repository… (Open Your Project Folder… in plain words) and Close. In git terms, it also gives the command that links `heres` into `~/.local/bin`, with Copy. Where Heres can update itself, it also shows the switch for automatic update checks.

Every step after the mode speaks the chosen mode's words, as the Setup section below does. Closing the window after the mode skips the rest: Settings has the same controls.

## Setup

The Setup section checks what Heres needs and connects Claude Code. It speaks the default mode's words: git terms in Engineering, plain words in Product.

- **Where Heres runs from**, shown only when Heres runs from a place that won't stay: a temporary copy macOS made because Heres wasn't moved after downloading, or its disk image. Quit Heres, drag it to Applications and open it from there. Until then, Connect… and Reconnect… are off.
- **Git**, Folder history in plain words: Installed with git's path, or Ready. Without git, Install Command Line Tools… (Install… in plain words) opens Apple's installer for its Command Line Developer Tools, which include git: click Install, agree to the license, and wait while macOS downloads them; Xcode isn't needed. The row then waits for the installer and checks for git every 3 seconds. Cancelling Apple's dialog changes nothing, and Open Installer Again opens it again. In git terms, the row also gives `brew install git`, Homebrew's git, with Copy.
- **Claude Code**: whether Heres' plugin is connected, read with `claude plugin list`. Heres looks for `claude` at `~/.local/bin/claude`, `/opt/homebrew/bin/claude`, `/usr/local/bin/claude` and `~/.claude/local/claude`.
  - **Not connected**: Connect… connects it. In git terms, the row also gives the terminal command, `claude plugin install heres --marketplace trenchrun/heres`, with Copy.
  - **Disabled**: the plugin is installed but off, and Connect… turns it on.
  - **Connected**, with the plugin's version in git terms: Reconnect… updates it and links it to this copy of Heres again.
  - **Not found**: Copy Commands copies `/plugin marketplace add trenchrun/heres` and `/plugin install heres@heres`, to enter one at a time in a Claude Code session. Claude Code shows the plugin's command, which links it to the Heres in `/Applications` or `~/Applications`, or the `heres` on its PATH, and you accept it there.
  - **Couldn't check**: Claude Code's message, and Try Again.
- **Updates**: the running version, and Check Now, which checks GitHub at once and shows the outcome in the update window. Where Heres can update itself, the switch Check for updates automatically, on by default, has it ask GitHub's latest release once a day; turning it on checks at the next hourly tick that's due, not at once. Elsewhere the row says why it doesn't update itself:
  - installed by Homebrew, which updates it with `brew upgrade heres`, with Copy;
  - not signed with a Developer ID, as a build of your own;
  - running from a place that won't stay, until it's in Applications;
  - in a folder you can't change.

Connect… first shows a sheet of what will change, and changes nothing until you click Connect:

- Claude Code adds the `heres` marketplace from GitHub (`trenchrun/heres`), when it isn't added yet.
- It installs the Heres plugin for all projects, or updates it when it's installed, and turns it on when it's off.
- It runs the plugin's command, shown in full, which links the plugin to this copy of Heres. Heres accepts that command for Claude Code only when it's the one the sheet showed, and stops with an error naming any other.
- Each new Claude Code session then gets Heres' skill, commands, hooks and tools. Heres changes nothing else.

The plugin links to the copy of Heres that connected it: after moving or replacing that copy, Reconnect… links it again. The Claude desktop app's Code tab reads the same plugins, but Heres hasn't been tested there yet. A failed action shows its message under its row.

## Modes

A mode is a choice of tool for every region of the window. Engineering mode is for software engineers: the commit graph with branch lanes, each commit's changed files and their line diffs, and actions on branches and worktrees. Product mode is for anyone who lets an AI agent work on their files: plain words, the timeline of versions with drafts not yet combined beside it, each version's details in its card when it's selected, each folder's changes not saved as a version yet as the first card of its track, a switcher for the folder and the drafts' folders, the agent's status as a sentence, Get latest, Get this version back, and Save a copy. It keeps Engineering's other tools, with Uncommitted, Worktrees, Ranges, Status, Send Selection, Fetch, Pull, Switch, New Branch and Remove and Clean Up off.

- **Tools that need the timeline:** Timeline card and Unsaved changes take effect only while History uses the timeline. With the lane graph, the commit pane shows, and the Uncommitted toggle shows the uncommitted changes.
- **The timeline:** while it's chosen, the branches menu, Follow HEAD, the Agents toggle, search and Edit ▸ Find… hide.
- **Timeline card:** the selected card holds who made the version, when, its description, its agents, the drafts and tags naming it, and its notes and comments, and the files pane takes the details pane's place. The folder's unsaved card holds what its changes are compared with, and an open range's header holds its ends and counts.
- **Drafts:** a toolbar button names the shown folder and lists the folder and each draft's folder, while there's more than one: each with its changes not saved as a version yet, its versions not yet combined, its last activity, Combined once its changes are in the main draft, and Folder missing for a folder that's gone. With Plain status on, each also shows its agent's sentence. Picking one opens it. With Drafts or Worktrees on, a draft's track header in the timeline opens its folder.
- **Plain status:** the toolbar shows the shown folder's agent status as a sentence, such as "Claude is working on Website" or "Claude needs you in Draft: new pricing page", and how many other folders need you; its tooltip gives the task, the times and each other folder that needs you. Each folder's sentence also shows on its track's header in the timeline. With Status on too, the badge and the sentence both show.
- **Get latest:** a button in the footer and Repository ▸ Get Latest (⇧⌘L), under Folder in plain words, check the online copy for new versions, then bring them into the folder's draft when it's behind its online copy and has no versions of its own that aren't online, as one action with one notice. Its label counts the new versions. When they can't come in, the notice says why. With Fetch or Get latest on, Heres also checks for new versions once when a window opens, without bringing them in.
- **Get this version back:** Get This Version Back… on a version's card and menu writes the folder's files as they were in it, and Get This File Back in a file's ⋯ menu writes one file. Changes not saved as a version yet are set aside first; Undo in the notice puts everything back while nothing has changed since. Getting the whole version back always asks first; a file asks only when it has unsaved changes or an agent works in the folder. Ignored files where the version writes stop it.
- **Save a copy:** Save a Copy… saves a version as a zip of its files, and Save a Copy of This File… saves one file, as the folder would hold them, to a place you pick. The folder and its versions don't change.
- **Task commits and Plain replies:** each review an agent reads from a repository in the mode carries instructions. With Plain replies, it asks for replies in plain words, without code, file names or git terms; with Task commits, for a commit once every comment has its reply. Task commits also tells each new agent session that you want a commit after each task, with a subject and body in plain words saying what changed for the project's users, nothing pushed unless you ask, and new branches and worktrees named in a few plain words. Claude Code takes it from the hook, and other MCP clients from the server's instructions; a change applies to new sessions. Neither shows anything in the window.

- **The first mode:** while no default mode is chosen, the setup assistant opens at launch and asks how you will use Heres. The mode you choose becomes the default.
- **Default mode:** the mode of every repository without its own. View ▸ Mode gives the front window's repository its own mode, and choosing the default's mode there removes it. Every open window applies a change at once.
- **Tools for:** each region's tools in the mode you pick. Words, History, Details and Changes each use one tool. Working state, Agent and Actions hold switches, and a switch that's off hides its controls, menu items and keys; what it holds, such as review drafts or notes, is kept and shows again when it's turned on. A tool changed from the mode's default is marked Changed, and Reset to Defaults brings back the mode's defaults.
- **Offers:** when something arrives for a tool that's off in the window's mode (an agent's notes, a range or the uncommitted changes from `heres diff`, review replies, ⌘↩ or ⇧⌘↩), the window offers the tool instead. Turn On turns it on in that mode and shows what arrived, and Dismiss drops it.

Heres keeps the modes in `modes.json` beside `settings.json`, each mode with only the tools that differ from its defaults. `heres review`, the hook, the MCP server and its review tools read it for Task commits and Plain replies, and never write it; when they can't read it, both count as off and the failure is reported. When the file can't be read, windows use Engineering's defaults and show why, launch asks no question, and Settings shows the error with Reset Modes, which rewrites the file empty.

## Agent context

These settings choose what Heres adds to an agent's context. Each shows how much of an agent's context it frees, at most, when turned off or lowered.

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

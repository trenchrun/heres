# Start preview: plan summary

## Goal

A site that needs a server shows in the Website view without a terminal and without asking the agent. When no server runs, **Start Preview** runs the command `.claude/launch.json` names, after showing it. Heres then shows the page, and stops the server when the window closes. When the server fails, Heres shows what it printed and offers a message for the agent.

This is step 10, `start-preview`, of [the roadmap's Modes](../../docs/modes-roadmap.md#order). It builds on:

- [`server-previews`](../server-previews/summary.md): `launch.json`, finding servers, their states and the live page;
- [`site-screenshots`](../site-screenshots/summary.md): pictures of each version, taken while the server runs;
- [`version-actions`](../version-actions/summary.md): action tools, and questions in sheets.

## Scope

- **Branch.** Planned, run and landed on `modes`, like every Modes plan.
- **The tool.** Start Preview (`startPreview`), in the Actions region after Save a copy. It's on in Product mode, off in Engineering mode, and works only while Website preview is on.
- **What can start.** An entry of `.claude/launch.json` with a command, while its server doesn't run in this worktree. Heres reads these fields as Claude's desktop app documents them:

  | Field | Use |
  |---|---|
  | `runtimeExecutable`, `runtimeArgs` | the command: `npm run dev` |
  | `program`, `args` | `node <program> <args>` |
  | `cwd` | a folder in the worktree, relative to its top level; `${workspaceFolder}` is that top level |
  | `env` | added to the server's environment |
  | `port`, `url` | the port wanted, 3000 without either |
  | `autoPort` | `false`: only that port will do |

  An entry whose command Heres can't use still names a server to find, and the view says what's wrong with it. That covers a `cwd` outside the worktree, both kinds of command at once, and control characters.
- **Where it shows.**
  - **No server runs:** each startable entry has a row with its name, its command and Start Preview.
  - **The page or pictures show:** a Server button in the view's bar opens the same rows in a popover. It's hidden for a site that shows from its files, unless Heres runs a server for it.
- **A row's states:**

  | State | Shows |
  |---|---|
  | can start | the command, Start Preview |
  | starting | "Starting…", Stop, its output behind a disclosure |
  | running, started by Heres | its address, Stop, its output behind a disclosure |
  | running, started by someone else | its address; Heres doesn't stop it |
  | failed | why, its output, Start Again, Copy for Your Agent |

- **The question.** The first press asks in a sheet that names the command, its variables and its folder. It says that this runs the project's own code, which may write files. Later presses start at once. Heres asks again when `launch.json` changes the command, its variables or its folder. The answer is kept per repository.
- **Finding the program.** On each start, Heres runs the user's login shell once to read its environment, then finds the program on its PATH. The server gets that environment. The project's command itself never runs through a shell.
- **The port.** The entry's port when it's free. When it's taken, `autoPort: false` refuses, and any other entry gets a free port. The server learns its port from `PORT`, and from a `--port` or `-p` argument that named the old one.
- **Stopping.** Heres stops only servers it started, with every process they started in their group:
  - from Stop;
  - when the window or the worktree's page closes, and when Heres quits or updates;
  - before Remove or Clean Up deletes the worktree;
  - when Start Preview or Website preview is turned off;
  - at the next launch, for those a crash of Heres left running.

  Closing the Website view or showing another worktree keeps it running, so Heres goes on taking pictures of the versions.
- **Pictures.** Once a server Heres started runs, the newest version's missing pictures are taken.
- **Without a startable entry,** the sentence to copy also asks the agent to add the server to `launch.json`, so the button shows next time.
- **Mock mode:** `?server=` gains the new states, and Start and Stop move between them.
- **Docs:** `docs/settings.md`, `docs/development.md`, `docs/modes-roadmap.md`, README (Product mode and Privacy) and `CLAUDE.md`. Approving this plan approves these `CLAUDE.md` edits:
  - Architecture: the GitCore, Heres and ProcessLookup lines;
  - the rule on what the app runs besides git gains two things, only from Start Preview: the login shell, to read its environment, which is the one exception to "never through a shell"; and the command `launch.json` names, as shown.

## Out of scope

- Starting a server without a press, such as when the Website view opens.
- Commands from anywhere but `launch.json`: a guess from `package.json`, or a command typed in Heres.
- Installing Node or a project's dependencies, and writing `launch.json`.
- Stopping or restarting a server someone else started.
- Building or running past versions.
- Restarting a server that stopped by itself, and restarting on a change to its configuration files.
- Keeping servers after the window closes, or their output after that.
- Agents starting Heres' servers, over the CLI or MCP.
- Processes a server moves out of its group, such as a build tool's background daemon.

## Approach

- **GitCore:** `LaunchFile` also reads an entry's command. `SiteServers.resolve` also takes the servers Heres started, so an entry finds its server on whichever port it took.
- **`ProcessLookup`:** a listening process's group, whether a port is free, and a free port.
- **The app:**
  - `ShellEnvironment` reads the login shell's environment.
  - `ServerRuns`, one for the app, starts, watches and stops servers by worktree, and keeps their output and their records.
  - The bridge asks the question and answers `startServer` and `stopServer`.
- **The page:**
  - `server-rows.js`, pure: the rows, the output without terminal codes, and the message for the agent.
  - `site-view.js` and `main.js`: the rows in both places, and the lookups.

### Starting a server

A decision, implemented in the bridge and `ServerRuns`:

1. The page sends the entry with the command and folder it showed. Heres reads `launch.json` again and refuses when they differ.
2. Heres asks, unless this repository already approved this command.
3. It reads the login shell's environment, for at most 10 seconds. When that fails, it uses its own, with Homebrew's folders and `/usr/local/bin` added to PATH.
4. It finds the program: a bare name on PATH, or a path relative to the entry's folder. The folder must exist inside the worktree, with symlinks resolved.
5. It chooses the port. A port is free when Heres can bind it on both the IPv4 and the IPv6 wildcard address.
6. It starts the command in its folder, in its own process group, with nothing on stdin. Variables apply in this order: the shell's, the entry's, then `PORT`.
7. The run is `starting` until a process of its group listens. Its page is on the chosen port when the group listens there, else on the group's lowest port.
8. The run ends when no process of its group is left. Unless Heres stopped it, it `failed`, whatever its exit code.

If the window closes meanwhile, nothing starts.

### Stopping a server

`SIGTERM` to the group, then `SIGKILL` to what's left after 3 seconds. Quitting waits at most 2 seconds before `SIGKILL`.

### Bridge contract

| Request | Params | Reply |
|---|---|---|
| `servers` | none | as today; each server gains `launch` and `run` |
| `startServer` | `{entry, command, folder}` | `{started}`, false when the user cancelled |
| `stopServer` | `{id}` | `{}`, once its processes are gone |

- `launch` is `{entry, command, folder}`, null for a server that can't start: the entry's place in the file, the command as one line of text, and the folder relative to the worktree.
- `run` is `{id, phase, output, reason}`, null for a server Heres didn't start. `phase` is `starting`, `running` or `failed`, and `output` is the last 16 KB.
- `startServer` fails with `launchChanged`, `portTaken`, `programMissing` or `startFailed`.
- A new event, `serversChanged`, tells the page that a run ended.

### Stored data

| Where | What |
|---|---|
| `UserDefaults`, `approvedServers.<repository>` | the approved commands with their folders, the last 50; the page can't write it |
| `started-servers.json`, beside `settings.json` | each running server's process and start time, and those of the Heres that started it |

At launch, Heres stops a recorded server only when its process still has the recorded start time and the Heres that started it is gone.

## Dependencies

None added. Swift 6.4.4 (tools 6.0, Swift 6 language mode), Node 24, macOS 14 at runtime, and no new git command.

- **`launch.json`:** [Claude Code's desktop documentation](https://code.claude.com/docs/en/desktop#configure-preview-servers), read in December 2026.
- **Checked on macOS 27.2,** with npm, Vite 8.4.6 and Next.js 16.5.3 in scratch folders:
  - With the PATH an app gets from the Dock, `npm` isn't found, and npm by its full path doesn't find `node`.
  - nvm's folder is on PATH only in an interactive login shell. Reading its environment took 0.8 seconds. It works with zsh and bash, and fails with tcsh, which falls back.
  - `Process` puts a command in its own group. `SIGTERM` to the group ended npm, Vite and Next.js within 0.03 seconds. When the starting app was killed, the server went on running.
  - Next.js reads `PORT`. Vite ignores it and listens on 5173.
  - A port taken on `0.0.0.0` still binds on the IPv6 wildcard, so both are tried.

## Open questions and defaults

| Question | Default, and why | What would change it |
|---|---|---|
| How to find `npm` and `node` | The login shell's environment (chosen): it finds what the user's terminal finds, and gives servers the keys in their profile | — |
| Confirming the command | Once per command and repository (chosen) | — |
| Where the shell runs | The home folder, so tools that act on entering a folder, such as direnv, run nothing of the project's | Projects whose Node version depends on such a tool |
| An agent that starts the same site while Heres runs it | Nothing special. Next.js refuses a second server in one folder and prints the first one's address and process. If the agent stops Heres' server, its row says it stopped | Agents often blocked by Heres' server |
| A port that's taken, without `autoPort` | A free port. Claude's app keeps some of these stopped by reading the script; Heres finds the server on any port, so it doesn't need to | — |
| A server that never listens | It stays "Starting…", with its output and Stop. No time limit, since a first build can be long | — |
| macOS 14 | `Process`' own group is checked only on 27.2. Heres checks each group, and signals the process alone when it has none | A server's processes left running there |

## Risk and rollback

- **Runs a project's code.** This is the first project command Heres runs. It runs only from the button, only as `launch.json` names it, and only after the sheet named it. The page can't approve a command. What `npm run dev` does is in `package.json`, and Heres doesn't ask again when that changes.
- **Runs the user's shell profile,** as opening a terminal does. Heres reads the environment from a temporary file only the user can read, and deletes it at once.
- **Writes in the folder.** Heres writes nothing there, but a dev server does: Next.js created `AGENTS.md` and `.next`. Such files can show as changes not saved as a version yet, and the sheet says so.
- **Read-only guarantee:** unchanged for git. No git command is added.
- **What could break:**
  - **Finding servers.** `resolve` and the `servers` reply gain fields. Without a started server, their results stay as they are, and the existing tests don't change.
  - **Left-over servers.** Covered by the records. A second copy of Heres doesn't stop the first one's.
  - **Quitting** takes up to 2 seconds longer with a server that ignores `SIGTERM`.
- **Stored data:** the two entries above and the `startPreview` switch in `modes.json` are new. Older versions ignore all three.
- **Rollback:** revert the steps' commits on `modes`, or don't merge `modes`. `started-servers.json` can then be deleted by hand.

## Step index

Expected size: about 1,900 lines including tests.

| # | Step | Depends on | Verified by |
|---|---|---|---|
| 1 | The command and its server: an entry's command, started servers in `resolve`, listening groups and free ports, the two requests and the reply's new fields | — | `swift test` (each field's shapes and problems, the command's text, a moved port's arguments, a started server on its own and on another port, a taken port on either address, the requests); `scripts/build.sh debug` |
| 2 | Running it in the app: `ShellEnvironment`, `ServerRuns`, the sheet and the approvals, every way of stopping; `CLAUDE.md` | 1 | `swift test` with scratch scripts as servers (the environment and its fallback, start to listening, a failure's output, a whole group stopped, one that ignores `SIGTERM`, a left-over one stopped and another Heres' kept, a changed command refused); `scripts/build.sh debug` |
| 3 | The tool and the model: the Start Preview switch, `server-rows.js`, the lookup's timing, the mock's states; `docs/development.md` | 2 | `swift test` (the catalog); `node --test` (rows, output without terminal codes, the agent's message, replies' parsing); `swift run make-fixtures`; mock-mode review of the switch in `settings.html?mock` |
| 4 | The view: the rows without a server and in the Server popover, the copied sentences, pictures once a server runs; `docs/settings.md`, README, `docs/modes-roadmap.md` | 3 | `node --test`; mock-mode review of `?mock=nextsite&mode=product` with each `?server=` state, and of `?mock=website&mode=product` unchanged; launch from the Dock, asked first: a Vite, a Next.js and a `program` site in scratch folders, a taken port, a failure, and no process left after closing the window, quitting, and a forced quit followed by a launch |

# Step 3: Docs, install.sh and the installed plugin

## Goal

The README makes the plugin the way to connect Claude Code, and keeps the hand-added setup as a short fallback. `install.sh` stops linking the skills and points to the plugin. The Settings page says how links and statuses come with the plugin. An attended run installs the plugin from the checkout's marketplace and checks it end to end: the commands, statuses, push, the server's dedup and parent process, and an update.

**Run attended:** the checks launch Heres and interactive Claude Code sessions, and install a plugin.

## Files affected

- `README.md`: the Claude Code plugin and Without the plugin sections, and the sections that mention the hooks, the skills, the server or push.
- `CLAUDE.md`, as approved with the plan: the install line, `heres plugin path`, and the architecture's plugin, marketplace and skills lines.
- `scripts/install.sh`: stops linking the skills, removes its old links, and prints the plugin's steps.
- `web/js/settings-model.js`: the Links unprompted cost, the Place tools off text, and the Agent status description.
- `web/test/settings-model.test.js`: the two new texts.

## Change surface

### `install.sh`

**Unchanged:** it builds the app, installs it in `~/Applications` and links `heres` into `~/.local/bin`.

**Old links:**
- It looks at the config folders it linked into before: `~/.claude`, and `$CLAUDE_CONFIG_DIR` when set and different once resolved.
- In each, it looks at `skills/heres` and `skills/heres-links`:
  - A link whose target is `<Application Support>/<bundle id>/skills/<name>` is removed, with a line naming it.
  - A link elsewhere, or a file or folder, is left, with a line saying it isn't one `install.sh` made.
  - Nothing there prints nothing.

**Printed steps** at the end, to add the plugin from this checkout:
- `claude plugin marketplace add "<checkout>"` and `claude plugin install heres@heres`.
- Each later `install.sh` reaches the plugin from the next session.
- The plugin and hand-added hooks or a hand-added server run side by side; the README's migration removes them.

**Header comment:** says what the script does now.

### Settings page (`settings-model.js`)

- **`links` cost:** names both places the description lives. In every session it is the linking skill's description, or a line of the MCP server's instructions in plugin sessions, and the skill each time an agent cites history.
- **`mcpPlaceTools` off text:** gets its own `offText`, no longer the shared `MCP_TOOLS_OFF`. It says the group isn't listed, agents use the `heres` commands, plugin sessions then link only when the user asks for Heres, and it applies to new sessions.
- **`agentStatus` description:** names the source of the statuses: the Claude Code plugin's hooks, or those set up by hand from the README.
- **No digits** in any of the new texts, as the existing test requires.

### README

**What it does:** the last bullet says Heres comes with a command and a Claude Code plugin.

**Build from source:** `install.sh` links the `heres` command, and prints how to add the plugin from the checkout.

**Usage:**
- The block gains `heres plugin path`.
- A bullet says it prints the folder of the plugin in the installed app, which the marketplace installs from.

**The skills paragraph:**
- The plugin carries `heres`.
- `heres-links` serves the hand-added route.
- In plugin sessions, unprompted links come from the MCP server's instructions, and follow Links unprompted while Place tools is on.

**`### Claude Code plugin`,** new, before the hooks section:
- **Install:**
  - In Claude Code, run `/plugin marketplace add trenchrun/heres`, then `/plugin install heres@heres`. From a shell, `claude plugin install heres --marketplace trenchrun/heres` does both.
  - Claude Code asks once to accept the command `heres plugin path`, which prints the plugin's folder in the installed Heres.
  - `heres` must be on the PATH Claude Code runs with.
- **What it holds:**
  - the `heres` skill, `/heres:heres`;
  - a table of the four commands with what each does;
  - the hooks of the section below;
  - the MCP server, listed in `/mcp` as `plugin:heres:heres`, with tools named `mcp__plugin_heres_heres__<tool>`;
  - the @-mention of the selection resource that the attended run finds.
- **Updates:** they follow Heres itself. After `brew upgrade heres` or `install.sh`, Claude Code installs the new copy in the next session.
- **Push:** `claude --dangerously-load-development-channels plugin:heres@heres`. Notices arrive as `<channel source="plugin:heres:heres">`.
- **Migrating from the hand-added setup:**
  - remove the hook entries from `settings.json`;
  - run `claude mcp remove heres` with the scope it was added in;
  - remove the two skill links.
  - Until then, hooks run twice, each Send still arriving once, and the skill is listed twice. A hand-added server with the same command makes Claude Code skip the plugin's.
- **Uninstall:** `claude plugin uninstall heres@heres` and `claude plugin marketplace remove heres`, before removing Heres.

**`### Without the plugin`:** for organizations that block third-party marketplaces or command sources, and for setting things up by hand.
- linking the two skills from Heres' Application Support folder with `ln -s` into `~/.claude/skills`, or `$CLAUDE_CONFIG_DIR/skills`;
- the hooks JSON, moved here from the hooks section, with its PATH and wrapper notes;
- `claude mcp add --scope user heres -- heres mcp`.

**The other sections:**
- The Claude Code hooks section still explains recording and delivery, and says the plugin adds the hooks, or Without the plugin shows them.
- MCP server: the plugin adds the server to Claude Code. Other clients add a stdio server running `heres mcp`.
- Push: both flags, `plugin:heres@heres` and `server:heres`.
- Agent status: "with the plugin, or the hooks set up by hand".
- Settings: the Links unprompted and Place tools bullets match the page.
- Development: loading the built plugin for one session, `claude --plugin-dir build/Heres.app/Contents/Resources/plugin`.
- **Anchors:** existing links to `#claude-code-hooks` and `#settings` still resolve.

**Kept in place:** the hooks block and the `claude mcp add` line that `PluginTests` reads.

### `CLAUDE.md`

**Commands:**
- the install line, to what `install.sh` does now;
- a line for `heres plugin path`;
- loading the built plugin for one session.

**Architecture:**
- **`plugin/`:** the Claude Code plugin's manifest, hooks, server entry and slash commands. `build.sh` bundles it at `Contents/Resources/plugin` with the `heres` skill.
- **`.claude-plugin/marketplace.json`:** the marketplace whose command source installs the plugin.
- **The skills line:** the app writes both skills to Application Support for the hand-added route, and the plugin carries `heres`.
- **The `heres-cli` line:** mentions `heres plugin path`.

## Verification

### Tests to add

`settings-model.test.js`:
- The Place tools row's off text says plugin sessions then link only on request. The other tool groups keep the shared text.
- The Links unprompted row's cost names the server's instructions.

### Commands

1. `node --test 'web/test/**/*.test.js'` and `swift test`. `PluginTests` still finds the README's hooks block and `claude mcp add` line.
2. `scripts/dev.sh`, then open `settings.html?mock`. Review the Links unprompted, Place tools and Agent status rows.
3. `scripts/install.sh`. Then:
   - it removes `~/.claude/skills/heres` and `heres-links` and their `$CLAUDE_CONFIG_DIR` twins, when they're its old links, and prints the plugin's steps;
   - `ls -l` on those folders confirms it.
4. **Asked first, attended,** in a scratch git repo in the scratchpad with a commit and a linked worktree. The plugin comes from this checkout's marketplace, and never beside a `--plugin-dir` copy, since two plugins named `heres` register one set of hooks.
   1. **Install** with `claude plugin marketplace add --scope local <checkout>` and `claude plugin install heres@heres --scope local`, accepting the command. Then `claude plugin details heres@heres` shows the version `0.1.0-<hash>`, the five skills, the nine hooks and the server.
   2. **Dedup.** If a hand-added `heres` server is registered, `/mcp` lists only it. Ask whether to remove it for the checks below, as the README's migration does. If it stays, skip the tool-name and channel-source checks and note that.
   3. **Launch Heres** (asked) on the scratch repo, and start an interactive session there:
      - the `/` menu lists `/heres:heres` and the four commands;
      - the toolbar shows the session's status from the plugin's hooks;
      - `/heres:walkthrough` shows a note set;
      - `/heres:this explain these lines`, with lines selected, explains them;
      - after a comment, `/heres:review` asks for ⇧⌘↩, waits, fixes the comment and replies to it.
   4. **Push.** Start a session with `--dangerously-load-development-channels plugin:heres@heres`. Then:
      - ⌘↩ in Heres brings a `<channel source="plugin:heres:heres">` notice, and `take_send` returns the selection;
      - `ps -o ppid= -p <the heres mcp process>` is the session's `claude` process.
   5. **@-mention:** find, in the `@` menu, how a prompt attaches the plugin server's `heres://selection`, and write it in the README.
   6. **Update.** Change a line of `plugin/README.md`, run `install.sh`, and start a new session. `claude plugin details heres@heres` shows a new hash once Claude Code's background run has reinstalled it, which may take a second session. Revert the line and run `install.sh` again.
   7. **Uninstall** with `claude plugin uninstall heres@heres --scope local` and `claude plugin marketplace remove heres`.
   8. **Optional, asked:** install the plugin at user scope for daily use, and migrate the hand-added hooks and server. These changes are the user's to approve.

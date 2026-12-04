# Agent plugin — plan summary

## Goal

Heres' Claude Code integration installs as one plugin, `heres`. It holds:
- the `heres` skill;
- the hooks that record agent status and deliver Sends;
- the `heres mcp` server;
- four slash commands.

The plugin ships inside `Heres.app`, so it always matches the installed `heres` command. A marketplace in Heres' repo adds it. The marketplace's one entry never changes between releases.

## Scope

- **The plugin**: `plugin/` in the repo, bundled at `Heres.app/Contents/Resources/plugin`.
  - `.claude-plugin/plugin.json`:
    - name `heres`, displayName `Heres`;
    - `version`, equal to the app's `CFBundleShortVersionString`;
    - a description;
    - author: the LICENSE's copyright holder;
    - `homepage` and `repository` `https://github.com/trenchrun/heres`;
    - `license` `MIT`;
    - keywords.
  - `hooks/hooks.json`: the README's nine Claude Code hook entries, with the same events and matchers, each running `heres hook`.
  - `.mcp.json`: server `heres`, command `heres`, args `["mcp"]`. That is the command `claude mcp add --scope user heres -- heres mcp` registers, so Claude Code drops the plugin's server while a hand-added one runs.
  - Skills:
    - `heres`, copied in by `build.sh` from `skills/heres`;
    - the four commands.
  - `README.md`: what the plugin is, and that `build.sh` adds the `heres` skill.
  - Not `heres-links`. In plugin sessions, unprompted links come from the MCP server's instructions. Those already follow Links unprompted, and need Place tools on.
- **Slash commands**: plugin skills with `disable-model-invocation: true`, at most 1,500 bytes each. Each uses Heres' MCP tool when it's listed, and otherwise the `heres` command. Each points to the `heres` skill's reference file for the details.

  | Command | Does |
  |---|---|
  | `/heres:review [focus]` | Reads the review comments still without a reply. With none, asks the user to press ⇧⌘↩ and waits for the review. Fixes what each comment asks and replies to each as it's done, without committing unless asked |
  | `/heres:walkthrough [what]` | Walks the user through changes with a note set shown in Heres. By default it covers the branch's work since its base, uncommitted changes included; otherwise what the user names |
  | `/heres:worktrees` | Summarizes the worktree overview: what each worktree holds, which overlap, and which can be cleaned up. It runs a cleanup command only when asked |
  | `/heres:this <request>` | Reads the selection in Heres and does the request with it. Without a request, it explains the selection |

- **`heres plugin path`** prints the folder of the plugin in the app the command belongs to, as one absolute path. It reads only the bundle. Outside an app bundle, or when the folder has no manifest, it exits 1.
- **The marketplace:**
  - `.claude-plugin/marketplace.json` sits at the repo root. It is named `heres` and has one entry, `heres`, whose source is `{"source": "command", "command": "heres plugin path"}`. That is copy mode, the default.
  - Users run `/plugin marketplace add trenchrun/heres` and `/plugin install heres@heres`.
  - Developers add the checkout's path instead.
- **Updates:**
  - Claude Code runs the command on install and on update, and once per session in the background.
  - In copy mode, the version is `<manifest version>-<hash of the files>`. So after `brew upgrade heres` or `install.sh`, the plugin updates in the next session without `/plugin update`.
- **Skill text:**
  - The `heres` core's Links paragraph names the server's instructions beside `heres-links`.
  - `mcp.md` gives the channel `source` for both a hand-added server (`heres`) and the plugin's (`plugin:heres:heres`).
- **Settings page text:**
  - The Links unprompted cost names the server's instructions line.
  - The Place tools off text says plugin sessions then link only on request.
  - The Agent status description names the plugin's hooks.
- **`install.sh`:**
  - It stops linking the skills.
  - It removes the skill links it made before: those in `~/.claude/skills` and `$CLAUDE_CONFIG_DIR/skills` that point into Heres' Application Support `skills/` folder.
  - It prints the commands that add the plugin from the checkout's marketplace.
- **Docs:**
  - The README gains a Claude Code plugin section first. It covers installing, what the plugin holds, push with the plugin, migrating from the hand-added setup, and uninstalling.
  - A short Without the plugin section keeps the skill links, the hooks JSON and `claude mcp add`.
  - `CLAUDE.md` covers the command, the install line and the architecture. Approving this plan approves the `CLAUDE.md` edits its steps list.

## Out of scope

- **A listing in `claude-plugins-official`.**
  - The docs say it takes no submissions through the directory portal. Push therefore still needs `--dangerously-load-development-channels plugin:heres@heres` at each interactive launch.
  - Anthropic's claude.ai directory serves claude.ai and Cowork, where Heres' CLI can't run.
- **Other fields and options:**
  - `channels` in `plugin.json`: it only prompts for a channel's `userConfig`, and the server has none.
  - `userConfig`: Heres' Settings stay the one place for switches.
- **A version check between the plugin and the CLI:** they ship in the same bundle.
- **Other routes and clients:**
  - Slash commands in the hand-added route.
  - Plugins for other agents, which use `heres mcp` through their own config.
  - Windows and Linux.
- **Unchanged behaviour:**
  - The hook, the server and the Application Support skills behave as today.
  - Heres still writes both skills at launch, for the hand-added route.
- **Homebrew:** its caveats and Install section belong to `public-release`. See "Plans that build on this one".

## Approach

1. **The plugin ships in the app.**
   - A marketplace entry with a `command` source runs `heres plugin path`. Claude Code copies the folder it prints.
   - Apple's Xcode plugin in `claude-plugins-official` uses the same pattern (`xcrun agent plugin path --plugin-format claude`).
   - The plugin and the CLI can't drift apart, and the marketplace file is static.
   - The marketplace sits in this repo, so the whole plan is built and verified locally, before `public-release` publishes the repo.
2. **Copy mode,** the default. Claude Code keeps a whole copy, and replaces it when the files' hash changes. The open questions say why not link mode.
3. **The commands the hand-added setup already uses,** from PATH: `heres hook` and `heres mcp`.
   - Claude Code drops a plugin server whose command matches a hand-added one.
   - Plugin hooks run through `sh -c` as settings hooks do, so `ProcessLookup` still finds the session's `claude` process.
   - Claude Code sets `CLAUDE_PROJECT_DIR` for plugin servers, the server's default repository.
   - Nothing needs `${CLAUDE_PLUGIN_ROOT}` except the commands' pointers to the skill's files.
4. **The repo layout.** `plugin/` holds only the plugin's own files. The skills stay in `skills/`, and `build.sh` assembles the bundled plugin. So each skill has one source.
5. **Tests keep the plugin in step** with the code and the README:
   - `hooks.json` covers exactly the hook's events, and equals the README's hooks block.
   - `.mcp.json` runs the README's command.
   - The manifest's version is the app's.
   - The commands' frontmatter and caps hold, and the skill files they point to exist.
   - The marketplace entry is checked.

## Dependencies

- No packages, tools or git commands.
- Unchanged: Swift 6.1.2, macOS 14, Node 24, git ≥ 2.36 at runtime.
- **Claude Code 2.1.337,** the installed version. The facts below come from code.claude.com/docs `plugins/manifest-reference`, `plugins/marketplace-reference`, `plugins/loading`, `plugins/components`, `plugins/cli-reference`, `channels-reference`, `mcp` and `hooks`.
- **`command` source:**
  - The command prints one absolute path and exits 0 within its timeout, 60 seconds by default. It runs through `sh` from the home directory.
  - Modes are `copy` (the default) and `link`.
  - It re-runs on install and on update, and once per session in the background.
  - The user accepts the command once; `--yes` accepts it in a script. The managed setting `disableCommandPluginSources` turns command sources off.
- **Plugin servers:**
  - Tools are `mcp__plugin_heres_heres__<tool>`. `/mcp` and the channel `source` name the server `plugin:heres:heres`.
  - A plugin server whose command matches a local, project or user server is dropped.
  - Stdio servers get `CLAUDE_PROJECT_DIR`, `CLAUDE_PLUGIN_ROOT` and `CLAUDE_PLUGIN_DATA`.
- **Plugin hooks:**
  - They merge with settings hooks.
  - A plugin's copy of a settings hook still runs: identical handlers are run once only within settings files.
  - The shell form runs through `sh -c`.
- **Plugin skills:**
  - A skill is invoked as `/heres:<name>`.
  - `disable-model-invocation: true` keeps the description out of context.
  - `skillOverrides` doesn't apply to plugin skills, and no switch turns off one plugin skill.
  - `${CLAUDE_PLUGIN_ROOT}` is substituted in their bodies.
- **Channels:** `--dangerously-load-development-channels plugin:<name>@<marketplace>` works for any marketplace, in interactive sessions only.
- **Local development:**
  - `claude --plugin-dir <path>` loads a plugin for one session, as `<name>@inline`.
  - `claude plugin validate [--strict] <path>` checks a manifest, a marketplace and the skills' frontmatter.
  - `claude plugin details <id>` lists a loaded plugin's components and version.
  - Two enabled plugins with the same name register only one set of hooks.

## Open questions and defaults

| Question | Default, and why | What would change it |
|---|---|---|
| Copy or link mode | Copy: a Homebrew upgrade removes the keg a link would point into | Homebrew installing the app at a stable path |
| Where the marketplace lives | Heres' repo: the file is static and testable locally | — |
| The marketplace's name | `heres`, so the plugin is `heres@heres` | More plugins by the same author: an umbrella marketplace |
| Unprompted links in plugin sessions | The server's instructions, with Place tools on. Settings and the README say so | — |
| How a plugin session @-mentions the selection resource | Found at step 3's launch from the `@` menu, and documented | — |
| Whether the plugin's server is a child of `claude`, which push routing needs | Assumed, as for a hand-added server. Step 3 checks it | Another parent: push falls back to the project folder's worktree, and the plan stops for guidance |
| A session running across an upgrade | Keeps its copy until Claude Code's background re-run installs the new one | — |
| Which links `install.sh` removes | Only links whose target is in Heres' Application Support `skills/` folder. Anything else is left, with a message | — |
| A hand-added setup beside the plugin | The README's migration removes it. Until then, hooks run twice (each Send is still taken once, and records get the same state), the skill is listed twice, and the server is dropped only for the same command | Claude Code deduplicating a plugin's copies of hooks |
| `CLAUDE_PLUGIN_ROOT` in copy mode | The cache copy, which holds `skills/heres`, so the commands' pointers resolve | — |

## Risk and rollback

- **Blast radius:**
  - new files: `plugin/` and `.claude-plugin/marketplace.json`;
  - the bundle, which gains `Contents/Resources/plugin`;
  - a new CLI subcommand;
  - the skill and Settings texts;
  - `install.sh`'s links;
  - the README and `CLAUDE.md`.
- **Read-only guarantee:** unchanged. `heres plugin path` reads only the bundle, and no git command is added.
- **What could break:**
  - **The developer's sessions lose the hand-linked skills** once `install.sh` removes the links, until the plugin is installed. `install.sh` prints the steps.
  - **PATH:** `heres` missing from Claude Code's PATH fails the install at the command. Removing Heres later makes each hook event a non-blocking error until the plugin is uninstalled. The README's uninstall order covers it.
  - **Organizations** that block command sources or third-party marketplaces (`disableCommandPluginSources`, `strictKnownMarketplaces`) keep the hand-added route.
  - **Code signing:** the plugin's files, `.claude-plugin/` and `.mcp.json` included, are sealed resources. Step 1 checks `codesign --verify --deep --strict`.
  - **Channels' research preview:** a change breaks only push.
- **Stored state:** Heres stores nothing new. Claude Code's plugin cache and settings are the user's, removed with `claude plugin uninstall heres@heres` and `claude plugin marketplace remove heres`.
- **Rollback:**
  - Revert the steps' commits.
  - Uninstall the plugin and remove the marketplace.
  - Run the earlier `install.sh` to link the skills again.

## Plans that build on this one

- **`public-release`** can run after this plan. When it runs:
  - Its step 2 caveats and README Install section point to the plugin instead of the skill links.
  - `package.sh` also checks that `Contents/Resources/plugin/.claude-plugin/plugin.json` is in the app.
  - Its release workflow's `swift test` holds the manifest's version to the tag's.
  - `trenchrun/heres` becomes the public marketplace once that plan publishes the repo.

## Step index

Expected size: about 900 lines, including tests and the commands' text.

| # | Step | Depends on | Verified by |
|---|---|---|---|
| 1 | **The plugin in the app.** `plugin/`'s manifest, hooks, server and README. `build.sh` bundles it with the `heres` skill. `heres plugin path` and its help. The repo's marketplace. The skill text on links and the channel source. `PluginTests` | — | `swift test`: the manifest, hooks against the hook's events and the README, the server's command, the version, the marketplace entry, `heres plugin path`'s cases. `scripts/build.sh`. `codesign --verify --deep --strict` on the app. `claude plugin validate --strict` on the built plugin and on the repo root. The built helper's `heres plugin path`. Asked first: a `claude -p` session in a scratch repo with `--plugin-dir` on the built plugin, whose `stream-json` init lists `heres:heres` and one Heres server, and whose session record names the `claude` process |
| 2 | **Slash commands.** `/heres:review`, `/heres:walkthrough`, `/heres:worktrees` and `/heres:this` as plugin skills, with their cap in `AgentCosts` | 1 | `swift test`: frontmatter, caps, and the files they point to. `claude plugin validate --strict` on the built plugin. Asked first, without Heres running: `claude -p --plugin-dir` sessions in a scratch repo with worktrees run `/heres:worktrees`, which summarizes the overview, and `/heres:this`, which gets "Heres isn't running." and asks the user to open Heres. The commands' text reviewed |
| 3 | **Docs, `install.sh` and the installed plugin.** README sections, `CLAUDE.md`, `install.sh`, and the Settings page's texts | 1, 2 | `node --test`. Mock-mode review of the Settings page. `scripts/install.sh`, which removes its old links and prints the steps. Asked first: in a scratch repo, the checkout's marketplace added and the plugin installed with `--scope local`. Then `claude plugin details` shows `0.1.0-<hash>`. An interactive session lists the commands, runs `/heres:walkthrough` and `/heres:review` against Heres, shows its status in Heres, and gets a push with the development flag, from a server whose parent is `claude`. The dedup with a hand-added server, the @-mention, and a rebuilt app reaching the next session. Then uninstall |

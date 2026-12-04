# Step 1: The plugin in the app

## Goal

`build/Heres.app/Contents/Resources/plugin` is a Claude Code plugin named `heres`. It holds the `heres` skill, the nine `heres hook` entries and the `heres mcp` server. `heres plugin path` prints its folder, for the repo's marketplace to install. Tests keep the plugin in step with the hook, the README and the app's version.

## Files affected

- `plugin/.claude-plugin/plugin.json` (new): the manifest.
- `plugin/hooks/hooks.json` (new): the hook entries.
- `plugin/.mcp.json` (new): the server.
- `plugin/README.md` (new): what the plugin is, and how it's assembled.
- `.claude-plugin/marketplace.json` (new): the marketplace, with its one command-source entry.
- `scripts/build.sh`: bundles `plugin/` with the `heres` skill at `Contents/Resources/plugin`.
- `Sources/heres-cli/CLI.swift`: `heres plugin path`: the command, its parsing, usage and help.
- `Sources/heres-cli/Hook.swift`: `hookEvents` becomes internal, for the tests.
- `skills/heres/SKILL.md`: the Links paragraph names the server's instructions.
- `skills/heres/mcp.md`: the channel `source` of a hand-added server and of the plugin's.
- `Tests/CLITests/PluginTests.swift` (new): the plugin's files, the marketplace and `pluginFolder`.
- `Tests/CLITests/CLITests.swift`: parsing `plugin path`.

## Change surface

### The plugin's files

**`plugin.json`:**
- `name`: `heres`. `displayName`: `Heres`.
- `version`: the `CFBundleShortVersionString` in `resources/Info.plist`, `0.1.0` today.
- `description`: one sentence saying the plugin connects Claude Code to the Heres app: links, the selection, reviews, notes, worktrees, agent status and push.
- `author`: `{"name": <the LICENSE's copyright holder>}`.
- `homepage` and `repository`: `https://github.com/trenchrun/heres`.
- `license`: `MIT`.
- `keywords`: such as `git`, `history`, `review`, `worktrees`, `macos`.
- No component paths. The standard layout finds `skills/`, `hooks/hooks.json` and `.mcp.json`. Also no `channels` or `userConfig`.

**`hooks/hooks.json`:** `{"hooks": …}`. The object under `hooks` equals the README's hooks block:
- one group per event in `CLI.hookEvents`;
- each group holds one `{"type": "command", "command": "heres hook"}`;
- `matcher` `AskUserQuestion` on `PreToolUse` and `idle_prompt` on `Notification`, and no matcher elsewhere.

**`.mcp.json`:** the server's command is the decision: it's the one `claude mcp add --scope user heres -- heres mcp` registers, so Claude Code drops the plugin's server while that one runs.

```json
{ "mcpServers": { "heres": { "command": "heres", "args": ["mcp"] } } }
```

**`plugin/README.md`:** a few lines covering:
- what the plugin holds;
- that `build.sh` adds `skills/heres` when it bundles the plugin into the app, so a session loads the built folder (`claude --plugin-dir build/Heres.app/Contents/Resources/plugin`), not this one;
- a pointer to the repo README's Claude Code plugin section.

### The marketplace

**`.claude-plugin/marketplace.json`:**
- `$schema`: `https://anthropic.com/claude-code/marketplace.schema.json`.
- `name`: `heres`.
- `owner`: `{"name": <the LICENSE's copyright holder>}`.
- `plugins`: one entry, with `name` `heres`, a one-line `description`, `homepage` `https://github.com/trenchrun/heres`, `category` `development`, and this source. It has no `mode`, so it is copy mode, and no `version` or component fields.

```json
{ "source": "command", "command": "heres plugin path" }
```

### `heres plugin path`

- **`CLICommand.pluginPath`:**
  - `parse` returns it for `["plugin", "path"]`.
  - `-h` or `--help` after `plugin` is `.help`.
  - `plugin` alone, another word, or more arguments is a `UsageError`.
  - A folder named `plugin` now opens as `./plugin`, and the help says so, as it does for `hook` and `mcp`.
- **`pluginFolder`** finds the plugin of an app:

  ```swift
  /// `<app>/Contents/Resources/plugin`; throws when `app` is nil or the folder has no `.claude-plugin/plugin.json`.
  static func pluginFolder(app: URL?) throws(CLIError) -> URL

  let folder = try CLI.pluginFolder(app: CLI.enclosingApp())
  ```

  - A nil app throws a message saying the command works only for the `heres` inside `Heres.app`, as under `swift run`.
  - A missing manifest throws a message naming the manifest's path.
  - It reads nothing else. It runs no git, reads no settings and doesn't check whether Heres is running.
- **`run`:**
  - It prints the folder's absolute path, without a trailing slash, as one line, and exits 0.
  - On an error it prints `heres: <message>` and exits 1.
  - `enclosingApp()` already resolves links, so a Homebrew install prints the keg's path.
- **Usage and help:** usage gains `heres plugin path`. The help gains one paragraph: it prints the folder of the Claude Code plugin in the `Heres.app` the command belongs to, for Claude Code's marketplace to install.

### `build.sh`

- After it copies `skills/` into the app, it copies `plugin/`, its dot entries included, to `Contents/Resources/plugin`.
- It then copies `skills/heres` to `Contents/Resources/plugin/skills/heres`, creating `skills/` there when the repo's `plugin/` has none.
- Both copies happen before signing, so the signature seals the plugin.

### Skill text

- **`SKILL.md`:** the Links paragraph's last sentence names where the rest of the linking guidance lives: the `heres-links` skill, or, with Heres' MCP server connected, its instructions. The core stays within `AgentCosts.skillCore`.
- **`mcp.md`:** "A channel notice from Heres" no longer fixes `source="heres"`. The source is `heres` for a server added by hand, and `plugin:heres:heres` for the plugin's. The file stays within `AgentCosts.skillReference`.

## Verification

### Tests to add

**`PluginTests`:** each test reads the repo's files through `#filePath`, as `SkillTests` does.
- **The manifest:**
  - `plugin.json` parses, with `name` `heres`.
  - Its `version` equals `CFBundleShortVersionString` in `resources/Info.plist`.
  - It has `license` `MIT`, `homepage` and a non-empty `author.name`.
- **The hooks:**
  - `hooks.json` has only the key `hooks`.
  - Its events are exactly `CLI.hookEvents`. Each has one group with one command hook running `heres hook`.
  - The matchers are `AskUserQuestion` on `PreToolUse` and `idle_prompt` on `Notification`, and absent elsewhere.
  - The object equals the README's fenced `json` block whose top-level key is `hooks`.
- **The server:**
  - `.mcp.json` holds exactly the server `heres`, with command `heres`, args `["mcp"]` and no `env`.
  - The README contains `claude mcp add --scope user heres -- heres mcp`.
- **The marketplace:**
  - It is named `heres`, and `owner.name` is non-empty.
  - Its one plugin is named as `plugin.json`'s `name`.
  - Its `source` equals `{"source": "command", "command": "heres plugin path"}`.
- **`pluginFolder`,** on temporary folders:
  - a nil app throws the bundle message;
  - an app without the manifest throws a message naming `<app>/Contents/Resources/plugin/.claude-plugin/plugin.json`;
  - an app with it returns that folder.

**`CLITests`:**
- `["plugin", "path"]` parses as `.pluginPath`.
- `["plugin", "-h"]`, `["plugin", "--help"]` and `["plugin", "path", "--help"]` parse as `.help`.
- `["plugin"]`, `["plugin", "x"]` and `["plugin", "path", "extra"]` are usage errors.
- `["./plugin"]` opens the folder.

`SkillTests` keeps holding the two edited files to their caps.

### Commands

1. `swift test --filter PluginTests`, then `swift test`.
2. `scripts/build.sh`. Then:
   - `build/Heres.app/Contents/Resources/plugin` holds `.claude-plugin/plugin.json`, `.mcp.json`, `hooks/hooks.json`, `README.md`, and `skills/heres` with `SKILL.md` and its five reference files.
   - `codesign --verify --deep --strict build/Heres.app` passes.
3. `build/Heres.app/Contents/Helpers/heres plugin path` prints the absolute path of that folder and exits 0.
4. `claude plugin validate --strict build/Heres.app/Contents/Resources/plugin` and `claude plugin validate --strict .`, which checks the marketplace, both pass.
5. **Asked first:** in a scratch git repo in the scratchpad, run a `claude -p` session with `--plugin-dir <absolute path to the built plugin> --output-format stream-json --verbose`, allowing `Bash(cat:*)`. Its prompt asks it to `cat` its session record in Heres' Application Support `sessions/`. The hooks and the server run the installed `heres` from PATH, not the build. Check that:
   - the `init` event lists the plugin, the `heres:heres` skill, and one Heres MCP server. That is `plugin:heres:heres`, or the hand-added `heres` when one is registered, since Claude Code drops the duplicate;
   - the record names the session's `claude` process and the scratch repo's worktree;
   - the record is gone once the session ends, or is left with a process that no longer runs if `SessionEnd` doesn't fire in `-p`, as `agent-status` found.

## Left to later steps

- The slash commands: step 2.
- The README, `CLAUDE.md`, `install.sh` and the Settings page's texts, including documenting `heres plugin path`: step 3.
- Installing from the marketplace, push and the server's parent process: step 3.

# Step 5 — `Heres.mcpb`

## Goal

The app carries an MCP Bundle that Claude's desktop app installs as an extension. Its chat can then use Heres' tools, run from the Heres in the user's Applications folder. Opening the file by hand works after this step. Step 6 adds Settings' button.

## Files affected

- `mcpb/manifest.json` (new): the bundle's manifest.
- `mcpb/server/heres-mcp` (new, executable): runs `heres mcp` from the installed app.
- `scripts/build.sh`: builds `Contents/Resources/Heres.mcpb` before signing.
- `scripts/bump-version.sh`: also sets the bundle manifest's `version`.
- `Tests/CLITests/MCPBTests.swift` (new): the manifest and the script.
- `Tests/CLITests/BumpVersionTests.swift`: the bundle manifest's version is bumped, and named when its version line is missing.
- `docs/mcp.md`: a Claude app section: what the extension does, opening the file, where it looks for Heres, removing it.
- `docs/development.md`: the `mcpb/` folder and how to check the built bundle.
- `CLAUDE.md`: the build command's output, and an Architecture line for `mcpb/`.

## Change surface

**The manifest,** MCPB manifest version 0.3. The values are decisions:

| Field | Value |
|---|---|
| `manifest_version` | `"0.3"` |
| `name`, `display_name` | `"heres"`, `"Heres"` |
| `version` | the app's version, as in `resources/Info.plist` and the plugin manifest |
| `description` | "Lets Claude read the comments you write in Heres, the Mac app that shows what your AI agent changed, and reply to them." |
| `author` | `{"name": "Max Toskhoparan"}`, as the plugin's |
| `homepage`, `license` | `"https://github.com/trenchrun/heres"`, `"MIT"` |
| `icon` | `"icon.png"`: the plugin's icon, copied in at build |
| `server.type` | `"binary"` |
| `server.entry_point` | `"server/heres-mcp"` |
| `server.mcp_config` | `command` `"/bin/bash"`; `args` `["${__dirname}/server/heres-mcp"]`; `env` `{"HOME": "${HOME}"}` |
| `compatibility` | `{"platforms": ["darwin"]}` |

- `/bin/bash` runs the script, so the server starts even if Claude's unpacking drops the executable bit. The `entry_point` stays executable for `mcpb validate`.
- `HOME` is passed explicitly, since the environment Claude gives servers isn't documented.

**The script,** `server/heres-mcp`. This is a decision:

1. If `$HOME/Applications/Heres.app/Contents/Helpers/heres` is an executable file, replace the shell with it, running `mcp`.
2. Else, the same for `/Applications/Heres.app/Contents/Helpers/heres`.
3. Else, print to stderr "Heres isn't in ~/Applications or /Applications. Move Heres.app to your Applications folder, then restart Claude." and exit 1.

It runs no other program, and reads no setting.

**The build.** `scripts/build.sh` assembles a staging folder under `build/`:

- `manifest.json`;
- `icon.png`, from `plugin/.claude-plugin/icon.png`;
- `server/heres-mcp`, mode 755.

It zips the folder with `/usr/bin/zip -X -r` into `build/Heres.app/Contents/Resources/Heres.mcpb`:

- `manifest.json` sits at the archive's root;
- the script keeps its mode;
- there are no macOS metadata entries.

This runs before `codesign`, so the app's signature seals the bundle.

**The version bump.** `scripts/bump-version.sh` sets `version` in `mcpb/manifest.json` as it does in the plugin manifest. A missing version line is named before `Info.plist` changes, as for the plugin manifest.

## Verification

Write the tests first. `swift test --filter MCPBTests` and `--filter BumpVersionTests`; then `swift test`.

- **The manifest:**
  - it parses;
  - it has each field of the table;
  - its version equals `Info.plist`'s and the plugin manifest's;
  - the `entry_point` exists and is executable in `mcpb/`;
  - the icon is the plugin's.
- **The script,** run with `bash` and `HOME` set to a temporary folder:
  - With a fake app in `$HOME/Applications` whose `heres` prints its arguments, it prints `mcp`, and stdin reaches it.
  - With neither app, it exits 1 with the message. This test is skipped when `/Applications/Heres.app` exists.
- **The bump:** the bundle manifest's version changes with the others, and a manifest without a version line is named.
- **Build:** `scripts/build.sh debug`, then:
  - `zipinfo build/Heres.app/Contents/Resources/Heres.mcpb` lists `manifest.json`, `icon.png` and `server/heres-mcp`, with `-rwxr-xr-x` on the script;
  - `codesign --verify --deep --strict build/Heres.app` passes.
- **The bundle runs the server:**
  1. Unzip it into the scratchpad.
  2. Make a scratch home whose `Applications/Heres.app` links to `build/Heres.app`.
  3. Pipe one `initialize` request into `HOME=<scratch home> bash <unzipped>/server/heres-mcp`, with `clientInfo.name` `claude-ai`.

  It answers with `serverInfo.name` `heres`, and exits when stdin ends.

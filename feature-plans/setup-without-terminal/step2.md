# Step 2: The plugin runs its own app

## Goal

The installed plugin runs the `heres` command inside the app it was installed from, without PATH. The marketplace entry switches to Claude Code's `link` mode, and its command also looks in the Applications folders. The plugin's scripts follow the links back to the app.

## Files affected

| File | Change |
|---|---|
| `.claude-plugin/marketplace.json` | the entry's source gains `"mode": "link"` and the new command |
| `plugin/scripts/heres.sh` | new: sourced by both scripts, finds the `heres` to run |
| `plugin/scripts/hook.sh` | runs `heres hook` through `heres.sh` |
| `plugin/scripts/mcp.sh` | runs `heres mcp` through `heres.sh` |
| `plugin/README.md` | the scripts run the app's own `heres`, else PATH's |
| `Tests/CLITests/PluginTests.swift` | the scripts' behaviour and the new entry |
| `docs/claude-code.md` | the plugin section: link mode, no PATH needed, and accepting the changed command once; Uninstalling's PATH sentence |
| `docs/install.md` | Download: the link is only for using `heres` in a terminal |
| `README.md` | Download: the same |

## Change surface

### The marketplace entry (build setting)

```json
"source": {
  "source": "command",
  "command": "PATH=\"$PATH:/Applications/Heres.app/Contents/Helpers:$HOME/Applications/Heres.app/Contents/Helpers\" heres plugin path",
  "mode": "link"
}
```

- The command keeps the caller's PATH first, so a `heres` on PATH still wins, as in Homebrew installs and `install.sh`'s link. Where PATH has none, it uses the app in `/Applications`, then in `~/Applications`.
- It respects Claude Code's limits: printable ASCII, under 500 characters, no run of 4 spaces.
- Step 3's `ClaudeCode.marketplaceCommand` must equal this command. Step 3's test checks it.

### The scripts (contract as behaviour)

`heres.sh` defines one function, sourced by `hook.sh` and `mcp.sh`. Each of those then `exec`s its subcommand with it, so the process chain stays `claude` → `bash` → `heres`, which `ProcessLookup` relies on.

1. Resolve the folder of the running script with symlinks followed (`cd -P`), since in link mode `${CLAUDE_PLUGIN_ROOT}/scripts` is a link into the app.
2. If `<that folder>/../../../Helpers/heres` is an executable file, the plugin sits in `Heres.app/Contents/Resources/plugin`: run it.
3. Else, if `heres` is on PATH, run it. This covers `--plugin-dir plugin` from a checkout, and copies installed before link mode.
4. Else write to stderr "Heres isn't in the app this plugin was installed from (<resolved folder>), and heres isn't on PATH. Open Heres and choose Connect to Claude, or reinstall the plugin." and exit 1.

Each script keeps a one-line comment saying what it runs. `hooks/hooks.json` and `.mcp.json` don't change.

## Verification

- **`swift test --filter PluginTests`:**
  - **Inside an app:** a temporary layout `Fake.app/Contents/Resources/plugin/scripts/` holds copies of the three scripts, and `Fake.app/Contents/Helpers/heres` is a stub that prints its arguments. A `cache/` folder holds a `scripts` link to that folder, as link mode makes it. Running `bash cache/scripts/hook.sh` with PATH `/usr/bin:/bin` prints `hook` from the stub. `mcp.sh` prints `mcp`.
  - **Outside an app:** the scripts in a plain folder, with a stub `heres` on PATH, run the stub.
  - **Neither:** exit 1, and stderr names the resolved folder.
  - **The marketplace:** the entry's source is exactly the block above.
- **Retired:** `aScriptReplacesItselfWithItsHeresCommand`, which compared the scripts' text with `exec heres <command>`. The three behaviour tests replace it and observe what the text check stood for, at the level that can see it.
- **The build:** `scripts/build.sh debug`, then `codesign --verify --deep --strict build/Heres.app`.
- **Validation:** `claude plugin validate --strict build/Heres.app/Contents/Resources/plugin`, and `claude plugin validate --strict .` for the marketplace.
- **A scratch install** with `CLAUDE_CONFIG_DIR` set to a scratchpad folder. It never touches the user's own Claude config.
  1. Copy `.claude-plugin/marketplace.json` into a scratch marketplace folder.
  2. Run `claude plugin install heres --marketplace <that folder> --json` with `build/Heres.app/Contents/Helpers` first on PATH. Its last line reports the shown command with `"mode":"link"`.
  3. Run it again with `--accept-command <sha256>`. It reports `"outcome":"ok"`.
  4. The cache entry's `scripts`, `hooks` and `.claude-plugin` are links into `build/Heres.app/Contents/Resources/plugin`.
  5. Run `env -i HOME="$HOME" PATH=/usr/bin:/bin bash <cache entry>/scripts/hook.sh </dev/null`. It fails with "heres hook expects Claude Code's hook input on stdin", not "command not found". That shows the app's helper ran.
- `swift test` passes.

## Left to later steps

Connect to Claude, which runs this install from the app, comes in step 3.

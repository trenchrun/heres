# The Heres plugin for Claude Code

The `heres` plugin holds the `heres` skill, the `heres hook` entries that record agent status and deliver Sends, and the `heres mcp` server and the slash commands `/heres:review`, `/heres:walkthrough`, `/heres:worktrees` and `/heres:this` in `skills/`. Its hooks and server run the `heres` command from `PATH`.

This folder holds only the plugin's own files. `scripts/build.sh` copies it into the app at `Contents/Resources/plugin` and adds `skills/heres` there, so load the built folder, not this one:

```sh
claude --plugin-dir build/Heres.app/Contents/Resources/plugin
```

The repository's marketplace installs the built folder that `heres plugin path` prints. [docs/claude-code.md](../docs/claude-code.md#claude-code-plugin) covers installing it.

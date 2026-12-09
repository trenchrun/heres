# The Heres plugin for Claude Code

The `heres` plugin holds the `heres` skill, the `heres hook` entries that record agent status and deliver Sends, and the `heres mcp` server and the slash commands `/heres:review`, `/heres:walkthrough`, `/heres:worktrees` and `/heres:this` in `skills/`. Its hooks and server run `heres hook` and `heres mcp` from `PATH`, through the scripts in `scripts/`.

This folder is the whole plugin, so a session can load it from the checkout:

```sh
claude --plugin-dir plugin
```

`scripts/build.sh` copies it into the app at `Contents/Resources/plugin`, and the repository's marketplace installs that copy, which `heres plugin path` prints. [docs/claude-code.md](../docs/claude-code.md#claude-code-plugin) covers installing it.

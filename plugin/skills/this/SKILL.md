---
name: this
description: Do a request with what is selected in Heres, or explain the selection.
disable-model-invocation: true
argument-hint: <request>
---

Do the user's request with what they selected in Heres. The request: $ARGUMENTS

Use Heres' MCP tools when they're listed, else the `heres` command. Read `${CLAUDE_PLUGIN_ROOT}/skills/heres/selection.md` first, and `${CLAUDE_PLUGIN_ROOT}/skills/heres/mcp.md` for the tools. On an error, follow Errors in `${CLAUDE_PLUGIN_ROOT}/skills/heres/SKILL.md`.

1. Read the selection: `read_selection`, else `heres selection`.
2. If its `repo` isn't this session's repository, say which repository it's from before going on.
3. Do the request with it. Without a request, explain what is selected.
4. Cite uncommitted lines as plain text, such as `src/app.js:40-58`, not as links.

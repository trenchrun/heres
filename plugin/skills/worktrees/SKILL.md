---
name: worktrees
description: Summarize the repository's worktrees from Heres' overview, which overlap and which can be cleaned up.
disable-model-invocation: true
---

Summarize the repository's worktrees. The user's request, if any: $ARGUMENTS

Use Heres' MCP tools when they're listed, else the `heres` command. Read `${CLAUDE_PLUGIN_ROOT}/skills/heres/mcp.md` for the tools, and Worktrees and Errors in `${CLAUDE_PLUGIN_ROOT}/skills/heres/SKILL.md`.

1. Read the overview: `read_worktrees`, else `heres worktrees`. Add `all` (`--all`) only when the request asks about paths.
2. For each worktree, give its branch, its commits ahead of and behind the base with the files changed, its uncommitted changes, its last activity and whether it's merged.
3. Say which worktrees overlap and on which files, and which can be cleaned up and why.
4. Give the cleanup hints as commands for the user. Run one only when the user asks.

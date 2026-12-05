---
name: walkthrough
description: Walk through changes with notes in Heres, by default the branch's work since its base.
disable-model-invocation: true
argument-hint: [what]
---

Walk the user through changes with a note set shown in Heres. What to cover, if given: $ARGUMENTS

Use Heres' MCP tools when they're listed, else the `heres` command. Read `${CLAUDE_PLUGIN_ROOT}/skills/heres/notes.md` and `${CLAUDE_PLUGIN_ROOT}/skills/heres/opening.md` first, and `${CLAUDE_PLUGIN_ROOT}/skills/heres/mcp.md` for the tools. On an error, follow Errors in `${CLAUDE_PLUGIN_ROOT}/skills/heres/SKILL.md`.

1. Cover what is named above, such as a commit, a range, a file or the uncommitted changes. When nothing is, cover the current branch's work since its base, uncommitted changes included, with the base from the worktree overview: `read_worktrees`, else `heres worktrees`.
2. Read the changes. Write a note set in reading order: a title, then up to 100 notes, each on a place, with a file and lines where it helps, explaining the change.
3. Show it: `show_notes`, else `heres notes`. This command is the user's request to open Heres.
4. Tell the user to step through the notes with ⌘[ and ⌘].

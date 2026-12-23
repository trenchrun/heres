---
name: heres
description: Use the Heres app when the user asks for it, to show a commit, a range of commits such as a branch's work, a file, lines or the uncommitted changes in Heres; walk them through changes with notes in Heres; read what they selected in Heres, as in "this commit" or "these lines"; wait for a selection they will send from Heres; address a review they send from Heres, or wait for one; or compare the repository's worktrees, what each holds, which overlap and which can be removed.
---

# Heres

Heres is a Git client for macOS: the commit graph, a commit's changed files and their diffs, a range of commits with their combined changes, and the uncommitted changes. The `heres` command opens it, prints links to it, shows your notes in it, reports what the user selected in it, prints the reviews the user sends from it, shows your replies, and compares the repository's worktrees.

## Links

Cite the commits, files and lines you point the user at as `[label](url)`, never inside backticks, with the URL that `heres link [--commit <rev>] [--file <path>] [--lines <n>[-<m>]] [--side old|new]` prints, or `heres link diff <a>...<b> [--file <path>] [--lines <n>[-<m>]] [--side old|new]` for a range between two commits. Uncommitted lines get no links: cite them as plain text, such as `src/app.js:40-58`. The rest of the guidance is in the `heres-links` skill or, with Heres' MCP server connected, in its instructions, unless the user turned it off.

## Commands

Before a command's first use in a conversation, read its file in this skill's folder:

| When | Command | Read first |
|---|---|---|
| The user asks to see something in Heres | `heres`, `heres diff` | `opening.md` |
| The user asks for a walk-through or notes in Heres | `heres notes` | `notes.md` |
| The session asks you to keep notes with a version | `heres notes --keep` | `version-notes.md` |
| The user refers to what they're looking at in Heres, or will send a selection | `heres selection`, `--wait` | `selection.md` |
| A review: sent with a prompt, referred to, or awaited; replying | `heres review`, `--wait`, `reply` | `reviews.md`, `rendered.md` for comments with a `quote`, a `page` or a `picture`, and `file-views.md` for comments with cells, a setting, a cell, a paragraph, a PDF page or a slide |
| Heres' MCP tools are connected, or a channel notice from Heres arrives | the MCP tools, `take_send` | `mcp.md` |

A prompt's text introduced as sent from Heres is a Send: a selection or a review the user sent, added by Heres' prompt hook. Read `selection.md` or `reviews.md` for its fields.

Never open Heres or post notes unprompted, even with `--background`, except notes kept with a version when the session asks for them: an open replaces what the window shows, can widen its branch scope and clear its search, and without `--background` takes focus. Links are the unprompted way to point.

`heres --help` lists every option.

## Worktrees

When the user asks about their worktrees, which parallel agents' work overlaps, or what to clean up, run `heres worktrees` in the repository. It prints each worktree's branch, commits ahead of and behind the base branch, files changed, uncommitted count, last activity, merged state, overlaps with other worktrees and cleanup hints, without Heres running. `--all` adds the changed paths, HEAD and merge-base hashes. Hints are commands for the user; run one only when the user asks.

## Errors

- Exit 1: give the message back to the user as it is. "Heres isn't running." and "Heres quit." mean asking the user to open Heres. `notes.md` and `reviews.md` list the messages that mean an input to fix instead.
- Exit 2: a mistake in the call; fix it. From `heres notes` and `heres review reply`, the message names the place in the input to fix, such as `notes[2].lines`.
- Exit 3: nothing was sent before the `--wait` timeout. Ask the user instead of waiting again unprompted.

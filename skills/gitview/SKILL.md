---
name: gitview
description: Show a commit or file in the gitview app when the user asks, or read what the user has selected in gitview when they refer to "this commit", "these lines" or what they're looking at in gitview.
---

# gitview

gitview is a macOS viewer for a repo's committed history: the commit graph, a commit's changed files and their diffs. The `gitview` command opens it and reports what the user has selected in it.

## Opening

Run `gitview [--commit <rev>] [--file <path>] [path]` only when the user asks to see something in gitview. It brings gitview to the front and selects the commit, and the file's diff when given.

- `path`: a folder in the repo, the current directory by default.
- `<rev>`: any git revision, such as `HEAD~1`, a tag or a short hash.
- `--file <path>`: relative to the current directory, or absolute. It needs `--commit`.

The window shows a notice when the commit isn't in its loaded history or doesn't change the file.

## Reading the selection

Run `gitview selection`. It prints `{"version": 1, "windows": [...]}`, the most recently focused window first. Use the first window unless the user names a repo. Each window has:

- `repo`: the repo's top level.
- `commit`: the selected commit's full hash, or null.
- `parent`: the commit it is compared with, `"empty"` for a root commit, or null.
- `file`: the shown diff's `path`, and its `oldPath` before a rename or copy; or null.
- `lines`: the diff lines the user selected, each with `kind` (`" "`, `"-"` or `"+"`), its `old` (parent) and `new` (commit) line numbers, null on the side that lacks it, and `text`. `truncated` is true when more were selected than listed.

When more context is needed, read it with git in `repo`: `git show <commit>`, `git diff <parent> <commit> -- <path>`.

## Errors

- Exit 1: give the message back to the user as it is. "gitview isn't running." means asking the user to open gitview.
- Exit 2: a mistake in the call; fix it.

## Limits

- gitview shows committed history only, not uncommitted changes.
- Its only writes are the user's own Fetch and Pull, from its toolbar or menu. The `gitview` command neither fetches nor pulls.
- Don't open it unprompted or repeatedly: each run takes focus.
